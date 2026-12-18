import PointFrames
import TransferTable

/-! Checked-value lineage on the bounded-loop fragment. A frame observes a scalar
as its word and a shared slice descriptor as its *current element count*. Dead
or otherwise unobserved slots can contain any word. This forgetful semantics
includes trapping/overflowing arithmetic as extra possible normal paths. -/
namespace Vva.Bounds
open Bundle Input PointFacts

abbrev Frame := Nat → Word

/-- An independent forward transition. Arbitrary payloads overapproximate
produced/consumed words. Only unprojected whole-slot copies preserve a value. -/
def advance (f : Frame) (fresh : Frame) : Transfer → Frame
  | .copy d a => fun i => if i = d then f a else f i
  | .move d a => fun i => if i = d then f a else if i = a then fresh i else f i
  | .forget w => fun i => if i ∈ w then fresh i else f i

/-- Connection to the existing slot machine on a normal checked copy. Dead
slots impose no observation, including the empty destination before the step. -/
theorem copy_observation {n} (s : Slots n Word) (d a : Fin n) (before fresh : Frame)
    (agree : ∀ j v, s j = some v → before j.val = v) {t}
    (ok : step id Bin.eval s (.copy d a) = some t) :
    ∀ j v, t j = some v → advance before fresh (.copy d.val a.val) j.val = v := by
  intro j v h
  cases hs : s a with
  | none => simp [step, hs] at ok
  | some x =>
    cases hd : s d with
    | some z => simp [step, hs, put, hd] at ok
    | none =>
      simp [step, hs, put, hd] at ok
      subst t
      by_cases eq : j = d
      · subst j; simp [setSlot] at h; subst v; simpa [advance] using agree a x hs
      · have ne : j.val ≠ d.val := fun e => eq (Fin.ext e)
        simp [setSlot, eq] at h
        simpa [advance, ne] using agree j v h

/-- Reverse lookup of a surviving predecessor value. -/
def source : Transfer → Nat → Option Nat
  | .copy d a, i => if i = d then some a else some i
  | .move d a, i => if i = d then some a else if i = a then none else some i
  | .forget w, i => if i ∈ w then none else some i

def origin : List Transfer → Nat → Option Nat
  | [], i => some i
  | a :: as, i => (origin as i).bind (source a)

inductive Runs : List Transfer → Frame → Frame → Prop where
  | nil : Runs [] s s
  | cons (fresh : Frame) : Runs ops (advance s fresh op) t → Runs (op :: ops) s t

theorem Runs.append (h : Runs p s t) (h' : Runs q t u) : Runs (p ++ q) s u := by
  induction h with
  | nil => exact h'
  | cons f _ ih => exact .cons f (ih h')

private theorem source_correct (op : Transfer) (s f : Frame) (i j : Nat)
    (h : source op i = some j) : advance s f op i = s j := by
  cases op with
  | copy d a => by_cases x : i = d <;> simp_all [source, advance]
  | move d a => by_cases x : i = d <;> by_cases y : i = a <;> simp_all [source, advance]
  | forget w => by_cases x : i ∈ w <;> simp_all [source, advance]

theorem Runs.tracks (run : Runs ops s t) (i j : Nat)
    (h : origin ops i = some j) : t i = s j := by
  induction run generalizing i j with
  | nil => simp [origin] at h; subst j; rfl
  | @cons tail s op t f run ih =>
    simp only [origin] at h
    cases k : origin tail i with
    | none => simp [k] at h
    | some v =>
      simp [k] at h
      exact (ih i v k).trans (source_correct op _ _ v j h)

inductive Cmp where | lt | le deriving DecidableEq, Repr

structure Loop where
  head : Nat
  access : Nat
  initOps : List Transfer
  toCmp : List Transfer
  cmp : Cmp
  lhs : Nat
  rhs : Nat
  cmpDst : Nat
  negDst : Nat
  afterGuard : List Transfer
  idx : Nat
  slice : Nat
  back : List Transfer
  deriving Repr

private def comparisonEffect (dst lhs rhs : Nat) : Transfer := .forget [dst, lhs, rhs]
private def negationEffect (dst src : Nat) : Transfer := .forget [dst, src]
private def branchEffect (src : Nat) : Transfer := .forget [src]
private def readEffect (dst : Nat) : Transfer := .forget [dst]

def Loop.guardEffects (p : Loop) : List Transfer :=
  [comparisonEffect p.cmpDst p.lhs p.rhs, negationEffect p.negDst p.cmpDst, branchEffect p.negDst]

def Loop.toRead (p : Loop) := p.guardEffects ++ p.afterGuard

def Loop.prefixOps (p : Loop) := p.toCmp ++ p.toRead

/-- The entry predicate describes a *successful* first runtime requires guard.
Nothing follows for an invocation that traps at entry. -/
def CountBound (s : Frame) := (s 1).toNat ≤ (s 0).toNat
def InBounds (p : Loop) (s : Frame) := (s p.idx).toNat < (s p.slice).toNat

def Start (p : Loop) (pc : Nat) (s : Frame) : Prop :=
  pc = p.head ∧ ∃ entry, CountBound entry ∧ Runs p.initOps entry s

def Cmp.holds (op : Cmp) (a b : Word) : Prop :=
  match op with
  | .lt => a.toNat < b.toNat
  | .le => a.toNat ≤ b.toNat

/-- Two observed PCs of a structured loop. The only route to the access is
the fallthrough of `if !(a OP b) { break }`. The other arm exits to straight
line code and never revisits either point. Backedges re-execute the guard. -/
inductive Edge (p : Loop) : Nat → Frame → Nat → Frame → Prop where
  | body : Runs p.toCmp s atCmp → p.cmp.holds (atCmp p.lhs) (atCmp p.rhs) →
      Runs p.toRead atCmp t → Edge p p.head s p.access t
  | again : Runs p.back s t → Edge p p.access s p.head t

def KeepsInputs (ops : List Transfer) : Prop :=
  origin ops 0 = some 0 ∧ origin ops 1 = some 1
instance (ops : List Transfer) : Decidable (KeepsInputs ops) := by unfold KeepsInputs; infer_instance

private theorem keeps (r : Runs ops s t) (pres : KeepsInputs ops) (bound : CountBound s) :
    CountBound t := by
  unfold CountBound at *
  rw [r.tracks _ _ pres.1, r.tracks _ _ pres.2]
  exact bound

/-- The certificate has two provenance chains ending at the same current loop
value. The entry ceiling is carried separately through every complete backedge. -/
def Cert (p : Loop) : Prop :=
  p.head ≠ p.access ∧ p.cmp = .lt ∧ KeepsInputs p.initOps ∧
  KeepsInputs p.prefixOps ∧ KeepsInputs p.back ∧
  origin p.toCmp p.rhs = some 1 ∧ origin p.prefixOps p.slice = some 0 ∧
  (origin p.toCmp p.lhs).isSome = true ∧
  origin p.toCmp p.lhs = origin p.prefixOps p.idx

instance (p : Loop) : Decidable (Cert p) := by unfold Cert; infer_instance

theorem loop_bounds (p : Loop) (h : Cert p) :
    Holds (Start p) (Edge p) p.access (InBounds p) := by
  rcases h with ⟨diff, strict, init, forward, back, rhs, desc, present, matching⟩
  let inv := fun pc s => (pc = p.head → CountBound s) ∧
    (pc = p.access → CountBound s ∧ InBounds p s)
  have all : ∀ pc, Holds (Start p) (Edge p) pc (inv pc) := by
    apply invariant
    · rintro pc s ⟨rfl, e, ce, reach⟩
      exact ⟨fun _ => keeps reach init ce, fun eq => False.elim (diff eq)⟩
    · intro pc s q t _ old edge
      cases edge with
      | body run guard tail =>
        have full := run.append tail
        have b := old.1 rfl
        refine ⟨fun e => False.elim (diff e.symm), fun _ => ⟨keeps full forward b, ?_⟩⟩
        cases hx : origin p.toCmp p.lhs with
        | none => simp [hx] at present
        | some x =>
          have hi : origin p.prefixOps p.idx = some x := matching.symm.trans hx
          rw [strict] at guard
          change _ < _ at guard
          rw [run.tracks _ _ hx, run.tracks _ _ rhs] at guard
          unfold InBounds
          rw [full.tracks _ _ hi, full.tracks _ _ desc]
          exact Nat.lt_of_lt_of_le guard b
      | again run =>
        exact ⟨fun _ => keeps run back ((old.2 rfl).1), fun e => False.elim (diff e)⟩
  exact fun s run => ((all _ s run).2 rfl).2

private def natToken (s : String) := decimal s.toList

private def commensurateSlice (t : Table) (ty : Nat) : Option Unit := do
  let ["ref", "shared", inner] ← typeWords (← t.types[ty]?) | none
  let ["slice", "shared", "3"] ← typeWords (← t.types[← natToken inner]?) | none

/-- Audit projection of the decoder's actual effects, including the structured
    special cases. Return has no successor, so its consumed result is observed
    only by this audit. -/
def transferWrites : Transfer → List Nat
  | .copy d _ => [d]
  | .move d a => [d, a]
  | .forget w => w

def decodedAudit (row : List String) : Option Transfer :=
  match row with
  | ["binary", d, op, a, b] =>
      if op == "\"<\"" || op == "\"<=\"" then do
        return comparisonEffect (← natToken d) (← natToken a) (← natToken b)
      else transfer row
  | ["unary", d, "\"!\"", a] => return negationEffect (← natToken d) (← natToken a)
  | ["if", a] | ["return", a] => return branchEffect (← natToken a)
  | ["read", d, "copy", _, "deref", "index", _] => return readEffect (← natToken d)
  | ["loop"] | ["break"] | ["continue"] | ["end"] => some (.forget [])
  | _ => transfer row

private def isCmp : List String → Bool
  | ["binary", _, op, _, _] => op == "\"<\"" || op == "\"<=\""
  | _ => false

private def isAccess : List String → Bool
  | ["read", _, "copy", _, "deref", "index", _] => true
  | _ => false

private abbrev Rows := List (List String)

private def selected (rows : List String) (fn : Nat) : Option (List Nat × Rows) := do
  let t ← Bundle.parse rows
  let header :: contract :: body ← t.bodies[fn]? | none
  let ["fn", _, "2", "3"] := words header | none
  let ["requires", _, "param:1", "param_len:0", "binary:<=:0:1"] := words contract | none
  let (decls, code) := body.span (fun row => (words row).head? == some "local")
  let tys ← decls.mapM localType
  let descTy ← tys[0]?
  commensurateSlice t descTy
  guard (tys[1]? == some 4 && tys.all (fun ty => [0, 1, 3, 4, descTy].contains ty))
  return (tys, ← code.mapM opWords)

private structure Test where
  cmp : Cmp
  left : Nat
  right : Nat
  cmpDst : Nat
  negDst : Nat

private def decodeTest (tys : List Nat) (row neg branch : List String) : Option Test := do
  let ["binary", c, op, lhs, rhs] := row | none
  let ["unary", n, "\"!\"", cond] := neg | none
  guard (branch == ["if", n] && c == cond)
  let cd ← natToken c
  let nd ← natToken n
  let l ← natToken lhs
  let r ← natToken rhs
  guard (tys[cd]? == some 1 && tys[nd]? == some 1 && tys[l]? == some 4 && tys[r]? == some 4)
  let cmp ← match op with
    | "\"<\"" => some Cmp.lt
    | "\"<=\"" => some Cmp.le
    | _ => none
  return ⟨cmp, l, r, cd, nd⟩

private def guardBlock (tys : List Nat) (ops : Rows) : Option (List Transfer × Test × Rows) := do
  let (before, rest) := ops.span (fun row => !isCmp row)
  let cmp :: neg :: branch :: brk :: close :: tail := rest | none
  guard (brk == ["break"] && close == ["end"])
  let test ← decodeTest tys cmp neg branch
  -- The structural guard decoder must agree with the audited row effects,
  -- including their operand order (not just the set of forgotten slots).
  let effects ← [cmp, neg, branch].mapM decodedAudit
  guard (decide (effects = [comparisonEffect test.cmpDst test.left test.right,
    negationEffect test.negDst test.cmpDst, branchEffect test.negDst]))
  return (← before.mapM transfer, test, tail)

private def readOperands (tys : List Nat) (row : List String) : Option (Nat × Nat × Nat) := do
  let ["read", dst, "copy", descriptor, "deref", "index", ix] := row | none
  let d ← natToken dst
  let s ← natToken descriptor
  let i ← natToken ix
  guard (tys[d]? == some 3 && tys[s]? == tys[0]? && tys[i]? == some 4)
  return (d, s, i)

def exitTransfer (tys : List Nat) (row : List String) : Option Transfer := do
  let ["return", result] := row | none
  let r ← natToken result
  guard (tys[r]? == some 3)
  return .forget [r]

private def backedge (tys : List Nat) (ops : Rows) : Option (List Transfer) := do
  let (after, rest) := ops.span (· != ["continue"])
  let cont :: close :: exitRows := rest | none
  guard (cont == ["continue"] && close == ["end"])
  let ret :: epilogue := exitRows.reverse | none
  let _ ← exitTransfer tys ret
  let _ ← epilogue.mapM transfer
  after.mapM transfer

/-- Decode the complete selected function, including the structured control
tail after the access. Unsupported instructions, calls, projected writes and
extra control transfers refuse. A shorter descriptor or weaker comparison
can decode perfectly well and still fail the proof at the selected read. -/
def parseLoop (rows : List String) (fn : Nat) : Option Loop := do
  let (tys, ops) ← selected rows fn
  let (pre, rest) := ops.span (· != ["loop"])
  let loopRow :: body := rest | none
  guard (loopRow == ["loop"])
  let (guardOps, test, tail) ← guardBlock tys body
  let (before, rest) := tail.span (fun row => !isAccess row)
  let read :: afterRead := rest | none
  let (d, s, i) ← readOperands tys read
  guard (decide (decodedAudit read = some (readEffect d)))
  let head := pre.length + 1
  return {
    head, access := head + guardOps.length + 5 + before.length
    initOps := ← pre.mapM transfer, toCmp := guardOps
    cmp := test.cmp, lhs := test.left, rhs := test.right
    cmpDst := test.cmpDst, negDst := test.negDst, afterGuard := ← before.mapM transfer
    idx := i, slice := s, back := readEffect d :: (← backedge tys afterRead)
  }

/-- The consumer selects the function and exact zero-based instruction ordinal.
Both the guard facts and their path to the read are recomputed from the file. -/
def checkAt (rows : List String) (fn pc : Nat) : Bool :=
  match parseLoop rows fn with
  | none => false
  | some p => decide (p.access = pc ∧ Cert p)

theorem file_bounds (rows : List String) (fn pc : Nat) (h : checkAt rows fn pc = true) :
    ∃ p, parseLoop rows fn = some p ∧ p.access = pc ∧
      Holds (Start p) (Edge p) pc (InBounds p) := by
  cases hp : parseLoop rows fn with
  | none => simp [checkAt, hp] at h
  | some p =>
    have ok : p.access = pc ∧ Cert p := of_decide_eq_true (by simpa [checkAt, hp] using h)
    exact ⟨p, rfl, ok.1, ok.1 ▸ loop_bounds p ok.2⟩

#print axioms copy_observation
#print axioms file_bounds

/-- A descriptor retains its complete referent identity (the caller chooses ρ,
e.g. formal2's Ref) and extent. Erasure forgets everything except the count. -/
inductive Cell (ρ : Type) where
  | word (w : Word) | flag (b : Bool) | slice (referent : ρ) (extent : Word) | unit
  deriving Repr, DecidableEq

abbrev Store (ρ : Type) := Nat → Option (Cell ρ)

def observe (s : Store ρ) : Frame := fun i =>
  match s i with
  | some (.word w) | some (.slice _ w) => w
  | some (.flag b) => if b then 1 else 0
  | some .unit | none => 0

def writeSlot (s : Store ρ) (i : Nat) (value : Option (Cell ρ)) : Store ρ :=
  fun j => if j = i then value else s j

/-- The first update wins when an instruction reuses a consumed slot as its
destination. Thus [(dst, value), (a, none), (b, none)] consumes then writes. -/
def writeSlots (s : Store ρ) : List (Nat × Option (Cell ρ)) → Store ρ
  | [] => s
  | (i,v) :: rest => writeSlot (writeSlots s rest) i v

/-- Concrete slot edits. Copy and move require a live operand. Output payloads
of arithmetic, reads, new descriptors and other explicit writes are arbitrary:
the relation proves preservation for *every* choice a normal instruction makes.
The full language independently checks initialization and ownership. -/
inductive SlotStep : Transfer → Store ρ → Store ρ → Prop where
  | copy : s a = some v → SlotStep (.copy d a) s (writeSlot s d (some v))
  | move : s a = some v → SlotStep (.move d a) s (writeSlot (writeSlot s a none) d (some v))
  | write (changes : List (Nat × Option (Cell ρ))) :
    SlotStep (.forget (changes.map Prod.fst)) s (writeSlots s changes)

private theorem writeSlots_other (s : Store ρ) (changes : List (Nat × Option (Cell ρ)))
    (j : Nat) (h : j ∉ changes.map Prod.fst) : writeSlots s changes j = s j := by
  induction changes with
  | nil => rfl
  | cons pair rest ih =>
    rcases pair with ⟨i,v⟩
    simp only [List.map_cons, List.mem_cons, not_or] at h
    simpa [writeSlots, writeSlot, h.1] using ih h.2

theorem SlotStep.projects (run : SlotStep op s t) :
    observe t = advance (observe s) (observe t) op := by
  funext i
  cases run with
  | @copy _ v d a live =>
    by_cases same : i = d <;> simp [advance, observe, writeSlot, same, live]
  | @move _ v d a live =>
    by_cases dst : i = d <;> by_cases src : i = a <;>
      simp_all [advance, observe, writeSlot]
  | write changes =>
    by_cases touched : i ∈ changes.map Prod.fst
    · simp [advance, touched]
    · simp [advance, touched, observe, writeSlots_other _ _ _ touched]

inductive SlotRuns : List Transfer → Store ρ → Store ρ → Prop where
  | nil : SlotRuns [] s s
  | cons : SlotStep op s t → SlotRuns rest t u → SlotRuns (op :: rest) s u

theorem SlotRuns.projects (run : SlotRuns ops s t) : Runs ops (observe s) (observe t) := by
  induction run with
  | nil => exact .nil
  | cons fst _ ih => exact .cons _ (fst.projects ▸ ih)

def compareWords : Cmp → Word → Word → Bool
  | .lt, x, y => decide (x.toNat < y.toNat)
  | .le, x, y => decide (x.toNat ≤ y.toNat)

/-- Execute the three data-dependent rows of the guard using the actual
comparison-result, negation-result and branch operand slots. A nonzero flag
takes the break arm and therefore cannot reach the selected access. -/
def fallthrough (p : Loop) (s : Store ρ) : Option (Store ρ) := do
  let .word x ← s p.lhs | none
  let .word y ← s p.rhs | none
  let cmp := writeSlots s [(p.cmpDst,some (.flag (compareWords p.cmp x y))), (p.lhs,none), (p.rhs,none)]
  let .flag positive ← cmp p.cmpDst | none
  let neg := writeSlots cmp [(p.negDst,some (.flag (!positive))), (p.cmpDst,none)]
  let .flag branch ← neg p.negDst | none
  if branch then none else return writeSlot neg p.negDst none

theorem fallthrough_projects {p : Loop} {s t : Store ρ} (run : fallthrough p s = some t) :
    p.cmp.holds ((observe s) p.lhs) ((observe s) p.rhs) ∧
    SlotRuns p.guardEffects s t := by
  cases hx : s p.lhs with
  | none => simp [fallthrough, hx] at run
  | some a =>
    cases a <;> try {simp [fallthrough, hx] at run}
    case word x =>
      cases hy : s p.rhs with
      | none => simp [fallthrough, hx, hy] at run
      | some b =>
        cases b <;> try {simp [fallthrough, hx, hy] at run}
        case word y =>
          let cmpOps : List (Nat × Option (Cell ρ)) :=
            [(p.cmpDst,some (.flag (compareWords p.cmp x y))), (p.lhs,none), (p.rhs,none)]
          let negOps : List (Nat × Option (Cell ρ)) :=
            [(p.negDst,some (.flag (!compareWords p.cmp x y))), (p.cmpDst,none)]
          let ifOps : List (Nat × Option (Cell ρ)) := [(p.negDst,none)]
          cases ok : compareWords p.cmp x y with
          | false => simp [fallthrough, hx, hy, writeSlots, writeSlot, guard, ok] at run
          | true =>
            constructor
            · simp only [observe, hx, hy]
              cases eq : p.cmp <;> simpa [eq, compareWords, Cmp.holds] using ok
            · have ht : t = writeSlots (writeSlots (writeSlots s cmpOps) negOps) ifOps := by
                simpa [fallthrough, hx, hy, writeSlots, writeSlot, guard, ok, cmpOps, negOps, ifOps] using run.symm
              rw [ht]
              exact .cons (.write cmpOps) (.cons (.write negOps) (.cons (.write ifOps) .nil))

def SlotStart (p : Loop) (pc : Nat) (s : Store ρ) : Prop :=
  pc = p.head ∧ ∃ entry r n len, entry 0 = some (.slice r len) ∧
    entry 1 = some (.word n) ∧ n.toNat ≤ len.toNat ∧ SlotRuns p.initOps entry s

inductive SlotEdge (p : Loop) : Nat → Store ρ → Nat → Store ρ → Prop where
  | body : SlotRuns p.toCmp s atCmp → fallthrough p atCmp = some afterCmp →
      SlotRuns p.afterGuard afterCmp t → SlotEdge p p.head s p.access t
  | again : SlotRuns p.back s t → SlotEdge p p.access s p.head t

theorem concrete_reach {p : Loop} {s : Store ρ} (path : Reach (SlotStart p) (SlotEdge p) pc s) :
    Reach (Start p) (Edge p) pc (observe s) := by
  induction path with
  | entry init =>
    rcases init with ⟨rfl,e,r,n,len,hd,hn,ok,run⟩
    exact .entry ⟨rfl, observe e, by simpa [CountBound, observe, hd, hn] using ok, run.projects⟩
  | step _ edge ih =>
    cases edge with
    | body before normal afterCmp =>
      have ⟨branch, run⟩ := fallthrough_projects normal
      exact .step ih (.body before.projects branch (run.projects.append afterCmp.projects))
    | again run => exact .step ih (.again run.projects)

/-- For every invocation, every reached iteration and all normal payload choices,
a live word index at the selected read is smaller than the live descriptor's
element count. No successful read or prior in-bounds check is a premise. -/
theorem file_slot_bounds (rows : List String) (fn pc : Nat) (h : checkAt rows fn pc = true) :
    ∃ p, parseLoop rows fn = some p ∧ p.access = pc ∧ ∀ {ρ : Type} (s : Store ρ),
      Reach (SlotStart p) (SlotEdge p) pc s → ∀ r len k,
        s p.slice = some (.slice r len) → s p.idx = some (.word k) → k.toNat < len.toNat := by
  obtain ⟨p, parse, eq, all⟩ := file_bounds rows fn pc h
  exact ⟨p, parse, eq, fun s path r len k hd hi => by
    simpa [InBounds, observe, hd, hi] using all (observe s) (concrete_reach path)⟩

#print axioms file_slot_bounds

/-- Embed every instruction in the existing formal1 scalar machine. Bound
slots outside the finite frame and dead slots both observe as zero. -/
def scalarFrame (s : Slots n Word) : Frame := fun i =>
  if h : i < n then (s ⟨i,h⟩).getD 0 else 0

private theorem scalar_live (s : Slots n Word) (i : Fin n) :
    scalarFrame s i.val = (s i).getD 0 := by simp [scalarFrame, i.isLt]

private def scalarWrites (i : Instr n) : List Nat :=
  (PointFacts.touched (.scalar i)).map Fin.val

def scalarTransfer : Instr n → Transfer
  | .copy d a => .copy d.val a.val
  | .transfer d a | .assign a d => .move d.val a.val
  | other => .forget (scalarWrites other)

private theorem scalar_stable {s t : Slots n Word} {i : Instr n}
    (run : step id Bin.eval s i = some t) (j : Nat) (other : j ∉ scalarWrites i) :
    scalarFrame t j = scalarFrame s j := by
  by_cases hj : j < n
  · have free : (⟨j,hj⟩ : Fin n) ∉ PointFacts.touched (.scalar i) :=
      fun m => other (List.mem_map.mpr ⟨_,m,rfl⟩)
    have eq := PointFacts.frame_preservation (fs := []) (.scalar run) ⟨j,hj⟩ free
    simp [scalarFrame, hj, eq]
  · simp [scalarFrame, hj]

private theorem put_destination {s t : Slots n Word} {v : Word} {d : Fin n}
    (ok : put s d v = some t) : t d = some v := by
  cases hd : s d with
  | some w => simp [put, hd] at ok
  | none =>
    simp [put, hd] at ok
    subst t
    simp [setSlot]

private theorem move_projects {s t : Slots n Word} {a d : Fin n}
    (dest : t d = s a)
    (stable : ∀ j, j ≠ d.val → j ≠ a.val → scalarFrame t j = scalarFrame s j) :
    scalarFrame t = advance (scalarFrame s) (scalarFrame t) (.move d.val a.val) := by
  funext j
  by_cases dst : j = d.val
  · subst j; simp [advance, scalar_live, dest]
  · by_cases src : j = a.val
    · simp only [advance, if_neg dst, if_pos src]
    · simpa only [advance, if_neg dst, if_neg src] using stable j dst src

/-- On all normal old-machine steps, including aliasing destinations and
ordered consumption, the projected transition is an allowed bounds-model step. -/
theorem scalar_projects {s t : Slots n Word} (i : Instr n)
    (run : step id Bin.eval s i = some t) :
    scalarFrame t = advance (scalarFrame s) (scalarFrame t) (scalarTransfer i) := by
  have forgot : ∀ j, scalarFrame t j = advance (scalarFrame s) (scalarFrame t) (.forget (scalarWrites i)) j := by
    intro j
    by_cases touch : j ∈ scalarWrites i
    · simp [advance, touch]
    · simpa only [advance, if_neg touch] using scalar_stable run j touch
  cases i with
  | lit | binary | drop => exact funext forgot
  | copy d a =>
    cases hs : s a with
    | none => simp [step, hs] at run
    | some v =>
      have hd := put_destination (by simpa [step, hs] using run : put s d v = some t)
      funext j
      by_cases eq : j = d.val
      · subst j; simp [scalarTransfer, advance, scalar_live, hd, hs]
      · simpa only [scalarTransfer, advance, if_neg eq] using
          scalar_stable run j (by simpa [scalarWrites, PointFacts.touched] using eq)
  | transfer d a =>
    cases hs : s a with
    | none => simp [step, hs] at run
    | some v =>
      have hd := put_destination (by simpa [step, hs] using run : put (setSlot s a none) d v = some t)
      exact move_projects (hd.trans hs.symm) (fun j od oa =>
        scalar_stable run j (by simp [scalarWrites, PointFacts.touched, od, oa]))
  | assign a d =>
    by_cases alias : a = d
    · simp [step, alias] at run
    · cases hs : s a with
      | none => simp [step, alias, hs] at run
      | some v =>
        have hd := put_destination (by simpa [step, alias, hs] using run : put (setSlot s a none) d v = some t)
        exact move_projects (hd.trans hs.symm) (fun j od oa =>
          scalar_stable run j (by simp [scalarWrites, PointFacts.touched, od, oa]))

#print axioms scalar_projects

/-- An explicit two-iteration witness supplements the arbitrary-visit theorem.
Payload choices below apply only to this existence check. The general proof
reads neither the choices nor the caller's concrete input. -/
private def chooseEdits (payload : Option (Cell ρ)) : List Nat → List (Nat × Option (Cell ρ))
  | [] => []
  | d :: consumed => (d,payload) :: consumed.map (fun a => (a,none))

private theorem edits_domain (v : Option (Cell ρ)) (xs : List Nat) :
    (chooseEdits v xs).map Prod.fst = xs := by
  cases xs <;> simp [chooseEdits, List.map_map, Function.comp_def]

private def chooseStep (s : Store ρ) (v : Option (Cell ρ)) (op : Transfer) :
    Option { t : Store ρ // SlotStep op s t } := do
  match op with
  | .copy d a =>
    match h : s a with
    | none => none
    | some _ => return ⟨_, .copy h⟩
  | .move d a =>
    match h : s a with
    | none => none
    | some _ => return ⟨_, .move h⟩
  | .forget xs =>
    return ⟨_, by simpa only [edits_domain] using SlotStep.write (s := s) (chooseEdits v xs)⟩

private def chooseRun (plan : Nat → Option (Cell ρ)) (s : Store ρ) (pos : Nat) :
    (ops : List Transfer) → Option { t : Store ρ // SlotRuns ops s t }
  | [] => some ⟨s, .nil⟩
  | op :: rest => do
    let ⟨t, step⟩ ← chooseStep s (plan pos) op
    let ⟨u, tail⟩ ← chooseRun plan t (pos+1) rest
    return ⟨u, .cons step tail⟩

private def trip (p : Loop) (s : Store Unit) :
    Option { t : Store Unit // SlotEdge p p.head s p.access t } := do
  let ⟨a, prefixRun⟩ ← chooseRun (fun _ => none) s 0 p.toCmp
  match eq : fallthrough p a with
  | none => none
  | some b =>
    let ⟨c, rest⟩ ← chooseRun (fun _ => none) b 0 p.afterGuard
    return ⟨c, .body prefixRun eq rest⟩

structure TwoVisits (p : Loop) where
  first : Store Unit
  headAfterFirst : Store Unit
  second : Store Unit
  arrived : Reach (SlotStart p) (SlotEdge p) p.access first
  backedge : SlotEdge p p.access first p.head headAfterFirst
  reentered : SlotEdge p p.head headAfterFirst p.access second
  zero : first p.idx = some (.word 0)
  one : second p.idx = some (.word 1)
  extentAtFirst : first p.slice = some (.slice () 2)
  extentAtSecond : second p.slice = some (.slice () 2)

private def sampleEntry : Store Unit
  | 0 => some (.slice () 2)
  | 1 => some (.word 2)
  | _ => none

/-- Producer choices for the first element (20), first sum (20), literal
increment (1) and first successor (1), with the emitted unit temporaries. -/
private def sampleBody : Nat → Option (Cell Unit)
  | 0 | 2 => some (.word 20)
  | 4 | 11 | 13 => some .unit
  | 7 | 9 => some (.word 1)
  | _ => none

private def sampleVisits (p : Loop) : Option (TwoVisits p) := do
  let init := fun i => if i == 0 || i == 2 then some (.word 0) else none
  let ⟨head, pre⟩ ← chooseRun init sampleEntry 0 p.initOps
  let ⟨fst, arrived⟩ ← trip p head
  let ⟨nextHead, back⟩ ← chooseRun sampleBody fst 0 p.back
  let ⟨snd, again⟩ ← trip p nextHead
  if h : fst p.idx = some (.word 0) ∧ snd p.idx = some (.word 1) ∧
    fst p.slice = some (.slice () 2) ∧ snd p.slice = some (.slice () 2) then
    return ⟨fst, nextHead, snd,
      .step (.entry ⟨rfl, sampleEntry, (), 2, 2, rfl, rfl, Nat.le_refl _, pre⟩) arrived,
      .again back, again, h.1, h.2.1, h.2.2.1, h.2.2.2⟩
  else none

def visitsTwice (rows : List String) (fn pc : Nat) : Bool :=
  match parseLoop rows fn with
  | some p => p.access == pc && (sampleVisits p).isSome
  | none => false

theorem file_two_visits (rows : List String) (fn pc : Nat) (h : visitsTwice rows fn pc = true) :
    ∃ p, parseLoop rows fn = some p ∧ p.access = pc ∧ Nonempty (TwoVisits p) := by
  cases hp : parseLoop rows fn with
  | none => simp [visitsTwice, hp] at h
  | some p =>
    cases hv : sampleVisits p with
    | none => simp [visitsTwice, hp, hv] at h
    | some v => exact ⟨p, rfl, by simpa [visitsTwice, hp, hv] using h, ⟨v⟩⟩

#print axioms file_two_visits
end Vva.Bounds
