import Std

/-! The sealed memory API after Machine.memory, at calls from checked IR.
A held lease includes a moved argument until transfer and a returned result
on exit. Frame ledger, page owners and translations are independent records.
A translation records the physical frame with its fixed flags, ignoring A/D.
Effects are ordered, on a single CPU, with disjoint result and machine storage. -/
namespace M1

inductive Frame where
  | image | data
  deriving DecidableEq, Repr

def Frame.id : Frame → UInt8
  | .image => 1
  | .data => 2

inductive Slot where
  | code | stack
  deriving DecidableEq, Repr

def page (address : UInt64) : Option Slot :=
  if address = 0x40000000 then some .code
  else if address = 0x40001000 then some .stack
  else none

inductive Lease where
  | free | held | mapped
  deriving DecidableEq, Repr

inductive Phase where
  | live | closed | finished
  deriving DecidableEq, Repr

structure Pages where
  code : Option Frame := none
  stack : Option Frame := none
  deriving DecidableEq, Repr

def Pages.get (p : Pages) : Slot → Option Frame
  | .code => p.code
  | .stack => p.stack

def Pages.set (p : Pages) (slot : Slot) (v : Option Frame) : Pages :=
  match slot with
  | .code => { p with code := v }
  | .stack => { p with stack := v }

structure State where
  image : Lease := .free
  data : Lease := .free
  owners : Pages := {}
  ptes : Pages := {}
  phase : Phase := .live
  deriving DecidableEq, Repr

def State.lease (s : State) : Frame → Lease
  | .image => s.image
  | .data => s.data

def State.count (s : State) (f : Frame) : Nat :=
  (s.lease f == .free).toNat + (s.lease f == .held).toNat +
  (s.owners.code == some f).toNat + (s.owners.stack == some f).toNat

def State.valid (s : State) : Bool :=
  s.count .image == 1 && s.count .data == 1 && s.ptes == s.owners &&
  (s.phase == .live || s.owners == {}) &&
  (s.phase != .finished || (s.image == .free && s.data == .free))

/-- Only equality with the two addresses, the frame's own permission and
zero deadline are inspected. A separate constructor for every result of
these comparisons keeps the universal proof finite. -/
inductive Call where
  | take
  | release (frame : Frame)
  | map (frame : Frame) (dest : Option Slot) (right : Bool)
  | unmap (dest : Option Slot)
  | run (zero : Bool)
  | close
  | finish
  deriving DecidableEq, Repr

def mapCall (f : Frame) (a : UInt64) (permission : UInt8) : Call :=
  .map f (page a) (permission == f.id)

inductive Effect where
  | pte (slot : Slot) (value : Option Frame)
  | owner (slot : Slot) (value : Option Frame)
  | mark (frame : Frame) (value : Lease)
  | scrub (slot : Slot)
  | invalidate (slot : Slot)
  | tag (value : Nat)
  | payload (frame : Frame)
  | enter
  | close
  | finish
  deriving DecidableEq, Repr

abbrev Trace := List Effect

def applyEffect (s : State) : Effect → State
  | .pte k v => { s with ptes := s.ptes.set k v }
  | .owner k v => { s with owners := s.owners.set k v }
  | .mark .image v => { s with image := v }
  | .mark .data v => { s with data := v }
  | .close => { s with phase := .closed }
  | .finish => { s with phase := .finished }
  | _ => s

def commit (s : State) (t : Trace) := t.foldl applyEffect s

def install (k : Slot) (f : Frame) : Trace :=
  [.pte k (some f), .owner k (some f), .mark f .mapped, .tag 0]

def refuse (f : Frame) : Trace := [.tag 1, .payload f]

def retire (k : Slot) (f : Frame) : Trace :=
  (if f = .data then [.scrub k] else []) ++
    [.pte k none, .invalidate k, .owner k none, .mark f .held, .tag 1, .payload f]

/-- Project the effects on the pool and frame results. For run, keep the
dispatch decision. Child effects on private data leave this projection alone.
None is a terminal kernel trap, distinct from a returning child event. -/
def plan (s : State) : Call → Option Trace
  | .take =>
    if s.phase = .finished then none
    else if s.image = .free then some [.mark .image .held, .tag 1, .payload .image]
    else if s.data = .free then some [.mark .data .held, .tag 1, .payload .data]
    else some [.tag 0]
  | .release f =>
    if s.phase ≠ .finished ∧ s.lease f = .held then some [.mark f .free] else none
  | .map f dest right =>
    if s.phase ≠ .live ∨ s.lease f ≠ .held then none
    else match dest with
      | none => some (refuse f)
      | some k => if (s.owners.get k).isNone && right then some (install k f)
                  else some (refuse f)
  | .unmap dest =>
    if s.phase ≠ .live then none
    else match dest with
      | none => some [.tag 0]
      | some k => match s.owners.get k with
        | none => some [.tag 0]
        | some f => some (retire k f)
  | .run zero =>
    if s.phase ≠ .live then none
    else if s.owners ≠ ⟨some .image, some .data⟩ then some [.tag 4]
    else if zero then some [.tag 3] else some [.enter]
  | .close =>
    if s.phase = .live ∧ s.owners = {} then some [.close] else none
  | .finish =>
    if s.phase = .closed ∧ s.image = .free ∧ s.data = .free then some [.finish] else none

def step (s : State) (c : Call) : Option State := (plan s c).map (commit s)

def execute : Option State → List Call → Option State
  | s, [] => s
  | s, c :: cs => execute (s.bind (step · c)) cs

theorem terminal (cs : List Call) : execute none cs = none := by
  induction cs with
  | nil => rfl
  | cons _ _ ih => exact ih

def Call.input : Call → Option Frame
  | .release f | .map f .. => some f
  | _ => none

/-- The exact balance of checked owners, counting the argument once at
entry and every published frame in the result buffer at exit. -/
def balance (s : State) (c : Call) (t : Trace) (f : Frame) : Bool :=
  (((commit s t).lease f == .held).toNat + (c.input == some f).toNat ==
    (s.lease f == .held).toNat + t.count (.payload f))

def preserves (s : State) (c : Call) : Bool :=
  match plan s c with
  | none => true
  | some t => (commit s t).valid && balance s c t .image && balance s c t .data

private def frames := [Frame.image, .data]
private def slots := [some Slot.code, some .stack, none]
private def leases := [Lease.free, .held, .mapped]
private def entries := [some Frame.image, some .data, none]
private def phases := [Phase.live, .closed, .finished]

def states : List State :=
  leases.flatMap fun i => leases.flatMap fun d =>
  entries.flatMap fun a => entries.flatMap fun b => phases.flatMap fun p =>
  let s : State := ⟨i,d,⟨a,b⟩,⟨a,b⟩,p⟩
  if s.valid then [s] else []

def calls : List Call :=
  [.take, .close, .finish, .run true, .run false] ++ slots.map .unmap ++
  frames.flatMap fun f => .release f :: slots.flatMap fun k => [.map f k true, .map f k false]

theorem mem_states (s : State) (h : s.valid) : s ∈ states := by
  have marks (m : Lease) : m ∈ leases := by cases m <;> decide
  have opts (o : Option Frame) : o ∈ entries := by
    cases o with
    | none => decide
    | some f => cases f <;> decide
  have modes (p : Phase) : p ∈ phases := by cases p <;> decide
  obtain ⟨i,d,⟨a,b⟩,pt,p⟩ := s
  have heq : pt = ⟨a,b⟩ := by
    simp only [State.valid, Bool.and_eq_true, beq_iff_eq] at h
    exact h.1.1.2
  subst pt
  simp only [states, List.mem_flatMap]
  exact ⟨i, marks i, d, marks d, a, opts a, b, opts b, p, modes p, by simp [h]⟩

theorem mem_calls (c : Call) : c ∈ calls := by
  cases c with
  | map f k r =>
    cases k with
    | some k => cases f <;> cases k <;> cases r <;> decide
    | none => cases f <;> cases r <;> decide
  | unmap k => cases k with
    | some k => cases k <;> decide
    | none => decide
  | release f => cases f <;> decide
  | run z => cases z <;> decide
  | _ => decide

private theorem all_steps : states.all (fun s => calls.all (preserves s)) = true := by
  decide +kernel

theorem conservation {s : State} {c : Call} {t : Trace}
    (h : s.valid) (ht : plan s c = some t) :
    (commit s t).valid ∧ ∀ f, balance s c t f = true := by
  have checked := List.all_eq_true.mp (List.all_eq_true.mp all_steps s (mem_states s h))
    c (mem_calls c)
  simp only [preserves, ht, Bool.and_eq_true] at checked
  exact ⟨checked.1.1, fun f => by cases f; exact checked.1.2; exact checked.2⟩

theorem all_prefixes {s u : State} (cs : List Call)
    (h : s.valid) (hr : execute (some s) cs = some u) : u.valid := by
  induction cs generalizing s with
  | nil => simp [execute] at hr; exact hr ▸ h
  | cons c cs ih =>
    simp only [execute, Option.some_bind, step] at hr
    cases ht : plan s c with
    | none => simp [ht, terminal] at hr
    | some t =>
      simp only [ht, Option.map_some] at hr
      exact ih (conservation h ht).1 hr

end M1
