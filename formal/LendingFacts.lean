import PointFacts

/-! D3a/D3b optional replay for a one-parameter, one-branch function.
The hot instruction is an observation of the pre-state. All normal paths to
it must discharge its predicate. The other arm may end at a return. -/
namespace Vva.LendingFacts
open Input

inductive Kind where | word | slice deriving DecidableEq, Repr
inductive Cmp where | ge | lt | le | gt deriving DecidableEq, Repr

def Cmp.eval : Cmp → Nat → Nat → Bool
  | .ge, x, y => y ≤ x
  | .lt, x, y => x < y
  | .le, x, y => x ≤ y
  | .gt, x, y => y < x

inductive IndexUse where | read | borrow deriving DecidableEq, Repr

inductive Op where
  | int (d v : Nat) | copy (d s : Nat) | assign (s d : Nat)
  | len (d a : Nat) | reborrow (d a : Nat) | compare (d : Nat) (c : Cmp) (x y : Nat)
  | clear (s : Nat) | irrelevant (d : Nat)
  | branch (c : Nat) | otherwise | join | ret
  | call (target argument required : Nat) | index (use : IndexUse) (descriptor subscript : Nat)
  deriving DecidableEq, Repr

private def integer (s : String) := decimal s.toList

private def sliceType (types : List String) (ty : Nat) : Bool := (do
  let ["ref", "shared", s] ← Bundle.typeWords (← types[ty]?) | none
  let ["slice", "shared", "3"] ← Bundle.typeWords (← types[← integer s]?) | none
  return true).getD false

private def elementRef (types : List String) (ty : Nat) : Bool := (do
  let ["ref", "shared", "3"] ← Bundle.typeWords (← types[ty]?) | none
  return true).getD false

/-- Decode the canonical, unary, parameter-0 scalar requires graph on the
actual numeric direct target. Other graphs and signatures refuse. -/
private def required (table : Bundle.Table) (target : Nat) : Option Nat := do
  let header :: clause :: param :: _ ← table.bodies[target]? | none
  let ["fn", _, "1", "3"] := words header | none
  let ["requires", _, "param:0", k, "binary:>=:0:1"] := words clause | none
  guard (Bundle.localType param == some 4)
  let ["usize", digits] := splitChar ':' k | none
  let limit ← integer digits
  guard (limit < 2^64)
  return limit

private def tokenCmp : String → Option Cmp
  | "\"<\"" => some .lt
  | "\">=\"" => some .ge
  | "\"<=\"" => some .le
  | "\">\"" => some .gt
  | _ => none

private def decode (table : Bundle.Table) (types : List Nat) (row : String) : Option Op := do
  let slotId := fun (s : String) => (slot types.length s).map Fin.val
  let ty := fun (s : String) => do types[← slotId s]?
  match ← Bundle.opWords row with
  | ["unit", d] => guard (ty d == some 0); return .irrelevant (← slotId d)
  | ["int", d, v] =>
    guard (ty d == some 4 || ty d == some 3)
    let v ← integer v
    guard (v < 2^63)
    return .int (← slotId d) v
  | ["read", d, "copy", a] =>
    guard (ty d == ty a && ty d == some 4)
    return .copy (← slotId d) (← slotId a)
  | ["assign", a, d] =>
    guard (ty d == ty a && (ty d == some 0 || elementRef table.types (← ty a)))
    return .assign (← slotId a) (← slotId d)
  | ["borrow", d, "shared", a, "deref"] =>
    guard (ty d == ty a && sliceType table.types (← ty a))
    return .reborrow (← slotId d) (← slotId a)
  | ["intrinsic", d, "\"vec_len\"", a] =>
    guard (ty d == some 4 && sliceType table.types (← ty a))
    return .len (← slotId d) (← slotId a)
  | ["binary", d, c, a, b] =>
    guard (ty d == some 1 && ty a == some 4 && ty b == some 4)
    return .compare (← slotId d) (← tokenCmp c) (← slotId a) (← slotId b)
  | ["drop", s] => return .clear (← slotId s)
  | ["if", c] => guard (ty c == some 1); return .branch (← slotId c)
  | ["else"] => return .otherwise
  | ["end"] => return .join
  | ["return", r] => guard (ty r == some 3); return .ret
  | ["call", d, target, a] =>
    guard (ty d == some 3 && ty a == some 4)
    let f ← integer target
    return .call f (← slotId a) (← required table f)
  | ["read", d, "copy", a, "deref", "index", k] =>
    guard (ty d == some 3 && ty k == some 4 && sliceType table.types (← ty a))
    return .index .read (← slotId a) (← slotId k)
  | ["borrow", d, "shared", a, "deref", "index", k] =>
    guard (elementRef table.types (← ty d) && ty k == some 4 && sliceType table.types (← ty a))
    return .index .borrow (← slotId a) (← slotId k)
  | ["read", d, "copy", a, "deref"] =>
    guard (ty d == some 3 && elementRef table.types (← ty a))
    return .irrelevant (← slotId d)
  | _ => none

def Op.branching : Op → Bool
  | .branch .. | .otherwise | .join => true
  | _ => false

def Op.site : Op → Bool
  | .call .. | .index .. => true
  | _ => false

structure Body where
  kind : Kind
  site : Nat
  before : List Op
  condition : Nat
  yes : List Op
  no : List Op
  afterJoin : List Op
  deriving Repr

/-- Consume the entire selected body, require exactly one if/else/end and one
physical observation, and retain the ordinal in the original instruction list. -/
def select (rows : List String) (name : String) : Option Body := do
  let table ← Bundle.parse rows
  let [block] := table.bodies.filter (fun b => ((b.head?.map words).getD [])[1]? == some ("\"" ++ name ++ "\"")) | none
  let header :: rest := block | none
  let ["fn", _, "1", "3"] := words header | none
  let (locals, code) := rest.span (fun s => (Bundle.localType s).isSome)
  let types ← locals.mapM Bundle.localType
  let first ← locals[0]?
  guard ((words first)[3]? == some "let")
  let ty ← types[0]?
  let kind ← if ty == 4 then some Kind.word else if sliceType table.types ty then some Kind.slice else none
  let ops ← code.mapM (decode table types)
  let [(_, pc)] := ops.zipIdx.filter (fun pair => pair.1.site) | none
  let (before, rest) := ops.span (!·.branching)
  let .branch c :: rest := rest | none
  let (yes, rest) := rest.span (!·.branching)
  let .otherwise :: rest := rest | none
  let (no, rest) := rest.span (!·.branching)
  let .join :: tail := rest | none
  guard (tail.all (!·.branching) && before.all (!·.site))
  return ⟨kind, pc, before, c, yes, no, tail⟩


/-- Shared concrete/symbolic register rules. The production checker supplies
initialization and types; irrelevant unit payloads can be erased. -/
structure Algebra (α : Type) where
  empty : α
  literal : Nat → α
  input : Kind → α
  length : α → α
  test : Cmp → α → α → α

private def write (slots : Nat → α) (d : Nat) (x : α) : Nat → α :=
  fun i => if i = d then x else slots i

def start (a : Algebra α) (k : Kind) := write (fun _ => a.empty) 0 (a.input k)

def step (a : Algebra α) (s : Nat → α) : Op → Nat → α
  | .int d k => write s d (a.literal k)
  | .copy d i | .reborrow d i => write s d (s i)
  | .assign i d => write (write s i a.empty) d (s i)
  | .len d i => write (write s i a.empty) d (a.length (s i))
  | .compare d c i j =>
    let t := write s i a.empty
    write (write t j a.empty) d (a.test c (s i) (t j))
  | .clear i => write s i a.empty
  | .irrelevant d => write s d a.empty
  | _ => s

/-- Stop at return or at the first site. The selector has checked that these
two paths exhaust the CFG and there is only one physical site in the body. -/
def observe (a : Algebra α) (s : Nat → α) : List Op → Option α
  | [] | .ret :: _ => none
  | .call _ arg k :: _ => some (a.test .ge (s arg) (a.literal k))
  | .index _ d k :: _ => some (a.test .lt (s k) (a.length (s d)))
  | i :: tail => observe a (step a s i) tail

structure EdgeReport (α : Type) where
  guardVal : α
  polarity : Bool
  claim : α
  deriving Repr

def remainingReports (a : Algebra α) (body : Body) (slots : Nat → α) (remaining : List Op) :
    List (EdgeReport α) :=
  if remaining.contains .ret then [] else
  let s := remaining.foldl (step a) slots
  let g := s body.condition
  let t := write s body.condition a.empty
  let arm := fun (code : List Op) (on : Bool) =>
    (observe a t (code ++ body.afterJoin)).map (fun claim => EdgeReport.mk g on claim)
  (arm body.yes true).toList ++ (arm body.no false).toList

def reports (a : Algebra α) (body : Body) :=
  remainingReports a body (start a body.kind) body.before

inductive Atom where | input | lit (v : Nat) deriving DecidableEq, Repr
def Atom.eval (arg : Nat) : Atom → Nat | .input => arg | .lit k => k
inductive Symbol where
  | other | num (v : Atom) | descriptor (extent : Atom) | guard (c : Cmp) (a b : Atom)
  deriving DecidableEq, Repr
inductive Value where
  | other | num (v : Nat) | descriptor (extent : Nat) | flag (v : Bool)
  deriving DecidableEq, Repr

def symbolic : Algebra Symbol where
  empty := .other
  literal k := .num (.lit k)
  input | .word => .num .input | .slice => .descriptor .input
  length | .descriptor v => .num v | _ => .other
  test | c, .num x, .num y => .guard c x y | _, _, _ => .other

/-- One immutable incoming slice descriptor may be exactly reborrowed. Its
extent is the only payload observation. For a word parameter the quantified
input is its unsigned value. -/
def concrete (arg : Nat) : Algebra Value where
  empty := .other
  literal k := .num k
  input | .word => .num arg | .slice => .descriptor arg
  length | .descriptor v => .num v | _ => .other
  test | c, .num x, .num y => .flag (c.eval x y) | _, _, _ => .other

def denote (arg : Nat) : Symbol → Value
  | .other => .other
  | .num a => .num (a.eval arg)
  | .descriptor a => .descriptor (a.eval arg)
  | .guard c a b => .flag (c.eval (a.eval arg) (b.eval arg))

def EdgeReport.map (f : α → β) (r : EdgeReport α) : EdgeReport β :=
  ⟨f r.guardVal, r.polarity, f r.claim⟩

def minimum (r : EdgeReport Symbol) : Option Nat :=
  match r.polarity, r.guardVal with
  | true, .guard .ge .input (.lit n) | false, .guard .lt .input (.lit n)
  | true, .guard .le (.lit n) .input | false, .guard .gt (.lit n) .input => some n
  | _, _ => none

def discharge (r : EdgeReport Symbol) : Bool :=
  match minimum r, r.claim with
  | some lo, .guard .ge .input (.lit n) => n ≤ lo
  | some lo, .guard .lt (.lit i) .input => i < lo
  | _, _ => false

def decision (rows : List String) (name : String) : Option (Nat × Bool) := do
  let body ← select rows name
  let paths := reports symbolic body
  return (body.site, !paths.isEmpty && paths.all discharge)

def failedAt (rows : List String) (name : String) (arg : Nat) : Option Nat := do
  let body ← select rows name
  guard ((reports (concrete arg) body).any (fun r =>
    r.guardVal == .flag r.polarity && r.claim == .flag false))
  return body.site


private theorem map_write (f : α → β) (s : Nat → α) (i : Nat) (v : α) :
    f ∘ write s i v = write (f ∘ s) i (f v) := by
  funext j
  by_cases h : j = i <;> simp [Function.comp, write, h]

private theorem map_length (arg : Nat) (v : Symbol) :
    denote arg (symbolic.length v) = (concrete arg).length (denote arg v) := by cases v <;> rfl

private theorem map_test (arg : Nat) (c : Cmp) (x y : Symbol) :
    denote arg (symbolic.test c x y) = (concrete arg).test c (denote arg x) (denote arg y) := by
  cases x <;> cases y <;> rfl

private theorem map_step (arg : Nat) (s : Nat → Symbol) (i : Op) :
    denote arg ∘ step symbolic s i = step (concrete arg) (denote arg ∘ s) i := by
  cases i <;> simp only [step, map_write, map_length, map_test, Function.comp_apply]
  all_goals try rfl
  case compare d c x y =>
    by_cases eq : y = x <;> simp [write, eq, Function.comp_apply, denote, symbolic, concrete]

private theorem map_start (arg : Nat) (k : Kind) :
    denote arg ∘ start symbolic k = start (concrete arg) k := by
  cases k <;> simp only [start, map_write] <;> rfl

private theorem map_before (arg : Nat) (s : Nat → Symbol) (code : List Op) :
    denote arg ∘ code.foldl (step symbolic) s =
      code.foldl (step (concrete arg)) (denote arg ∘ s) := by
  induction code generalizing s with
  | nil => rfl
  | cons i tail ih => simpa only [List.foldl_cons, map_step] using ih (step symbolic s i)

private theorem map_observe (arg : Nat) (s : Nat → Symbol) (code : List Op) :
    (observe symbolic s code).map (denote arg) = observe (concrete arg) (denote arg ∘ s) code := by
  induction code generalizing s with
  | nil => rfl
  | cons i tail ih =>
    cases i <;> simp only [observe, Option.map_some, map_test, map_length, Function.comp_apply]
    all_goals first | rfl | (rw [ih, map_step]) | (simp [Option.map, map_test, map_length] <;> rfl)

private theorem map_arm (arg : Nat) (s : Nat → Symbol) (g : Symbol) (on : Bool) (code : List Op) :
    (((observe symbolic s code).map (fun x => EdgeReport.mk g on x)).toList).map (EdgeReport.map (denote arg)) =
      ((observe (concrete arg) (denote arg ∘ s) code).map (fun x => EdgeReport.mk (denote arg g) on x)).toList := by
  rw [← map_observe]
  cases observe symbolic s code <;> rfl

theorem reports_refine (arg : Nat) (b : Body) :
    (reports symbolic b).map (EdgeReport.map (denote arg)) = reports (concrete arg) b := by
  by_cases stopped : b.before.contains .ret = true
  · simp only [reports, remainingReports, stopped, ↓reduceIte, List.map_nil]
  · simp only [reports, remainingReports, stopped, Bool.false_eq_true, ↓reduceIte, List.map_append, map_arm]
    have s := map_before arg (start symbolic b.kind) b.before
    rw [map_start] at s
    have g := congrFun s b.condition
    simp only [Function.comp_apply] at g
    simp only [map_write, s, g]
    rfl

private theorem minimum_sound (r : EdgeReport Symbol) (lo arg : Nat)
    (m : minimum r = some lo) (edge : denote arg r.guardVal = .flag r.polarity) : lo ≤ arg := by
  unfold minimum at m
  split at m <;> simp_all [denote, Atom.eval, Cmp.eval]

private theorem discharge_sound (r : EdgeReport Symbol) (arg : Nat) (ok : discharge r = true)
    (edge : denote arg r.guardVal = .flag r.polarity) : denote arg r.claim = .flag true := by
  unfold discharge at ok
  split at ok
  · rename_i lo k hmin hclaim
    have lower := minimum_sound r lo arg hmin edge
    simp_all [denote, Atom.eval, Cmp.eval]
    omega
  · rename_i lo i hmin hclaim
    have lower := minimum_sound r lo arg hmin edge
    simp_all [denote, Atom.eval, Cmp.eval]
    omega
  · contradiction

/-- A reachable observation at the selected ordinal is the report taken by
the actual comparison. It sees the scalar argument before call consumption,
or the literal index and this descriptor's extent before the read. -/
def SafeAt (b : Body) : Prop := ∀ (arg : Nat) (r : EdgeReport Value),
  r ∈ reports (concrete arg) b → r.guardVal = .flag r.polarity → r.claim = .flag true

theorem file_sound (rows : List String) (name : String) (pc : Nat)
    (yes : decision rows name = some (pc, true)) :
    ∃ b, select rows name = some b ∧ b.site = pc ∧ SafeAt b := by
  cases h : select rows name with
  | none => simp [decision, h] at yes
  | some b =>
    simp [decision, h] at yes
    refine ⟨b, rfl, yes.1, ?_⟩
    intro arg r mem edge
    rw [← reports_refine] at mem
    obtain ⟨s, hs, rfl⟩ := List.mem_map.mp mem
    exact discharge_sound _ _ (yes.2.2 _ hs) edge

theorem file_refuted (rows : List String) (name : String) (pc arg : Nat)
    (bad : failedAt rows name arg = some pc) :
    ∃ b, select rows name = some b ∧ b.site = pc ∧ ¬ SafeAt b := by
  cases h : select rows name with
  | none => simp [failedAt, h] at bad
  | some b =>
    by_cases hx : (reports (concrete arg) b).any (fun r =>
        r.guardVal == .flag r.polarity && r.claim == .flag false) = true
    · have existsBad : ∃ r ∈ reports (concrete arg) b, r.guardVal = .flag r.polarity ∧ r.claim = .flag false := by simpa using hx
      simp [failedAt, h, existsBad, guard] at bad
      refine ⟨b, rfl, bad, ?_⟩
      intro safe
      obtain ⟨r, mem, obs⟩ := List.any_eq_true.mp hx
      simp at obs
      have yes := safe arg r mem obs.1
      simp_all
    · have noBad : ¬ ∃ r ∈ reports (concrete arg) b, r.guardVal = .flag r.polarity ∧ r.claim = .flag false := by simpa using hx
      simp [failedAt, h, noBad, guard, failure] at bad



/-- Number each surviving instruction by its ordinal in the original program.
The control markers else/end simply dispatch into the common suffix. -/
def armCode (b : Body) (on : Bool) : List (Op × Nat) :=
  let yesStart := b.before.length + 1
  let noStart := yesStart + b.yes.length + 1
  let joinStart := noStart + b.no.length + 1
  (if on then b.yes.zipIdx yesStart else b.no.zipIdx noStart) ++ b.afterJoin.zipIdx joinStart

private theorem arm_ops (b : Body) (on : Bool) :
    (armCode b on).map Prod.fst = (if on then b.yes else b.no) ++ b.afterJoin := by
  cases on <;> simp [armCode, List.zipIdx_map_fst]

inductive Cursor where
  | setup (arg : Nat) (slots : Nat → Value) (remaining : List Op)
  | arm (arg : Nat) (slots : Nat → Value) (remaining : List (Op × Nat))

def Entry (b : Body) (p : Nat) (s : Cursor) : Prop :=
  ∃ arg, p = 0 ∧ s = .setup arg (start (concrete arg) b.kind) b.before

/-- Straight-line steps advance their real pc, including through the guard
prefix. The branch consumes its Boolean and chooses only the matching arm.
A return cannot reach the tail. The observation precedes call/read effects. -/
inductive Advance (b : Body) : Nat → Cursor → Nat → Cursor → Prop where
  | setup {p arg s op rest} (continues : op ≠ .ret) :
      Advance b p (.setup arg s (op :: rest)) (p + 1)
        (.setup arg (step (concrete arg) s op) rest)
  | choose {p arg s on op q rest}
      (test : s b.condition = .flag on) (arm : armCode b on = (op, q) :: rest) :
      Advance b p (.setup arg s []) q
        (.arm arg (write s b.condition (concrete arg).empty) ((op, q) :: rest))
  | next {p q arg s op nextOp rest}
      (continues : op ≠ .ret) (prior : op.site = false) :
      Advance b p (.arm arg s ((op, p) :: (nextOp, q) :: rest)) q
        (.arm arg (step (concrete arg) s op) ((nextOp, q) :: rest))

/-- At a call this tests the actual argument against the callee clause. At an
index it tests the current subscript against the current descriptor's extent. -/
def SiteSafe : Cursor → Prop
  | .arm arg s ((.call _ a k, _) :: _) =>
    (concrete arg).test .ge (s a) ((concrete arg).literal k) = .flag true
  | .arm arg s ((.index _ d k, _) :: _) =>
    (concrete arg).test .lt (s k) ((concrete arg).length (s d)) = .flag true
  | _ => True

private def SoundRemaining (b : Body) : Cursor → Prop
  | .setup arg s rest => ∀ r ∈ remainingReports (concrete arg) b s rest,
      r.guardVal = .flag r.polarity → r.claim = .flag true
  | .arm arg s rest => ∀ v, observe (concrete arg) s (rest.map Prod.fst) = some v → v = .flag true

private theorem remaining_next (a : Algebra α) (b : Body) (s : Nat → α) (op : Op) (rest : List Op)
    (run : op ≠ .ret) :
    remainingReports a b s (op :: rest) = remainingReports a b (step a s op) rest := by
  simp [remainingReports, Ne.symm run]

private theorem chosen_sound (b : Body) (arg : Nat) (s : Nat → Value) (on : Bool) (v : Value)
    (h : SoundRemaining b (.setup arg s [])) (taken : s b.condition = .flag on)
    (read : observe (concrete arg) (write s b.condition (concrete arg).empty)
      ((if on then b.yes else b.no) ++ b.afterJoin) = some v) : v = .flag true := by
  apply h ⟨s b.condition, on, v⟩ _ taken
  cases on <;> simp_all [remainingReports]

private theorem remaining_step (b : Body) {p q : Nat} {s t : Cursor}
    (e : Advance b p s q t) (inv : SoundRemaining b s) : SoundRemaining b t := by
  cases e with
  | setup continues =>
    simp only [SoundRemaining] at inv ⊢
    rwa [remaining_next _ _ _ _ _ continues] at inv
  | choose test arm =>
    intro v read
    rw [← arm, arm_ops] at read
    exact chosen_sound _ _ _ _ _ inv test read
  | @next q arg s op nextOp rest continues prior =>
    intro v read
    apply inv v
    cases op <;> simp_all [Op.site, observe]

theorem holds_of_safe (b : Body) (h : SafeAt b) :
    PointFacts.Holds (Entry b) (Advance b) b.site SiteSafe := by
  have inv : ∀ p, PointFacts.Holds (Entry b) (Advance b) p (fun s => SoundRemaining b s) := by
    apply PointFacts.invariant
    · rintro p s ⟨arg, rfl, rfl⟩
      exact h arg
    · intro p s q t _ hp e
      exact remaining_step b e hp
  intro c path
  have ok := inv b.site c path
  cases c with
  | setup => trivial
  | arm arg s rest =>
    cases rest with
    | nil => trivial
    | cons head tail =>
      obtain ⟨op, pos⟩ := head
      cases op <;> first | trivial | exact ok _ rfl

theorem file_holds (rows : List String) (name : String) (pc : Nat)
    (positive : decision rows name = some (pc, true)) :
    ∃ b, select rows name = some b ∧ b.site = pc ∧
      PointFacts.Holds (Entry b) (Advance b) pc SiteSafe := by
  obtain ⟨b, code, rfl, safe⟩ := file_sound _ _ _ positive
  exact ⟨b, code, rfl, holds_of_safe b safe⟩




/-- Negative witnesses run from entry. The evaluator returns a step only
with its derivation in the same relation used by the positive theorem. -/
private def advance? (b : Body) (p : Nat) (c : Cursor) :
    Option { next : Nat × Cursor // Advance b p c next.1 next.2 } := do
  match c with
  | .setup arg slots (op :: rest) =>
    if live : op ≠ .ret then
      return ⟨⟨p + 1, .setup arg (step (concrete arg) slots op) rest⟩, .setup live⟩
    else none
  | .setup arg slots [] =>
    match eq : slots b.condition with
    | .flag on =>
      match arms : armCode b on with
      | (op, q) :: rest =>
        return ⟨⟨q, .arm arg (write slots b.condition (concrete arg).empty) ((op,q) :: rest)⟩,
          .choose eq arms⟩
      | [] => none
    | _ => none
  | .arm arg slots ((op, k) :: (nextOp, q) :: rest) =>
    if eq : k = p then
      if live : op ≠ .ret then
        if noSite : op.site = false then
          return ⟨⟨q, .arm arg (step (concrete arg) slots op) ((nextOp,q) :: rest)⟩,
            eq ▸ Advance.next live noSite⟩
        else none
      else none
    else none
  | .arm _ _ _ => none

private instance (c : Cursor) : Decidable (SiteSafe c) := by
  cases c with
  | setup => exact isTrue trivial
  | arm arg s code =>
    cases code with
    | nil => exact isTrue trivial
    | cons head _ =>
      obtain ⟨op, pos⟩ := head
      cases op <;> unfold SiteSafe <;> infer_instance

private def search (b : Body) (target : Nat) : Nat → (p : Nat) → (c : Cursor) → Bool
  | 0, _, _ => false
  | fuel+1, p, c =>
    if p = target ∧ ¬ SiteSafe c then true
    else match advance? b p c with
      | some next => search b target fuel next.val.1 next.val.2
      | none => false

private theorem search_reaches (b : Body) (target fuel p : Nat) (c : Cursor)
    (path : PointFacts.Reach (Entry b) (Advance b) p c) (bad : search b target fuel p c = true) :
    ¬ PointFacts.Holds (Entry b) (Advance b) target SiteSafe := by
  induction fuel generalizing p c with
  | zero => contradiction
  | succ fuel ih =>
    simp only [search] at bad
    split at bad
    · rename_i wrong
      obtain ⟨rfl, no⟩ := wrong
      exact PointFacts.refuted path no
    · split at bad
      · rename_i next _
        exact ih _ _ (.step path next.property) bad
      · contradiction

/-- Fuel bounds only the search for a concrete negative example. Returning
true gives a derivation. All-input positive proofs are unfuelled. -/
def counterpath (rows : List String) (name : String) (arg : Nat) : Option Nat := do
  let b ← select rows name
  let fuel := b.before.length + b.yes.length + b.no.length + b.afterJoin.length + 3
  if search b b.site fuel 0 (.setup arg (start (concrete arg) b.kind) b.before)
  then some b.site else none

theorem file_counterpath (rows : List String) (name : String) (pc arg : Nat)
    (bad : counterpath rows name arg = some pc) :
    ∃ b, select rows name = some b ∧ b.site = pc ∧
      ¬ PointFacts.Holds (Entry b) (Advance b) pc SiteSafe := by
  cases h : select rows name with
  | none => simp [counterpath, h] at bad
  | some b =>
    simp only [counterpath, h, Bind.bind, Option.bind] at bad
    split at bad
    · rename_i found
      cases bad
      exact ⟨b, rfl, rfl, search_reaches b b.site _ 0 _ (.entry ⟨arg, rfl, rfl⟩) found⟩
    · contradiction

#print axioms file_sound
#print axioms file_refuted
#print axioms file_holds
#print axioms file_counterpath
end Vva.LendingFacts
