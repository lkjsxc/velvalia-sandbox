import Scalar

namespace Vva.Calls

inductive Expr where
  | arg (i : Nat)
  | lit (v : Word)
  | bin (op : Bin) (a b : Expr)
  deriving Repr, DecidableEq

def Expr.eval (ρ : Nat → Word) : Expr → Word
  | .arg i => ρ i
  | .lit v => v
  | .bin op a b => op.eval (a.eval ρ) (b.eval ρ)

/-- The production runtime diagnostic kinds for checked signed arithmetic. -/
inductive TrapKind where
  | overflow | zeroDivisor
  deriving Repr, DecidableEq

def TrapKind.code : TrapKind → Nat
  | .overflow => 1
  | .zeroDivisor => 2

/-- Zero-based function-table index and instruction ordinal (excluding local
    declarations), together with the source token carried by that exact row.
    The ordinal distinguishes two rows even if their source tokens coincide. -/
structure RowSite where
  function : Nat
  row : Nat
  source : String
  deriving Repr, DecidableEq

structure Located (κ : Type) where
  site : RowSite
  kind : κ
  deriving Repr, DecidableEq

abbrev Trap := Located TrapKind

abbrev Outcome := Except Trap Word

instance : DecidableEq Outcome := by
  intro a b
  cases a with
  | error a =>
    cases b with
    | error b => exact decidable_of_iff (a = b) ⟨congrArg Except.error, Except.error.inj⟩
    | ok b => exact isFalse (by intro h; contradiction)
  | ok a =>
    cases b with
    | error b => exact isFalse (by intro h; contradiction)
    | ok b => exact decidable_of_iff (a = b) ⟨congrArg Except.ok, Except.ok.inj⟩

/-- Exact signed arithmetic. Division uses truncation toward zero; remainder
    has the dividend's sign. Unary negation is subtraction from implicit zero. -/
inductive CheckedOp where
  | add | sub | mul | div | rem
  deriving Repr, DecidableEq

def CheckedOp.exact : CheckedOp → Int → Int → Int
  | .add => (· + ·)
  | .sub => (· - ·)
  | .mul => (· * ·)
  | .div => Int.tdiv
  | .rem => Int.tmod

def CheckedOp.division : CheckedOp → Bool
  | .div | .rem => true
  | _ => false

def Fits (z : Int) : Prop := -(2^63 : Int) ≤ z ∧ z < 2^63
instance (z : Int) : Decidable (Fits z) := inferInstanceAs (Decidable (_ ∧ _))

def CheckedOp.failure (op : CheckedOp) (a b : Word) : Option TrapKind :=
  if op.division then
    if b = 0 then some .zeroDivisor
    else if a = BitVec.intMin 64 ∧ b = -1 then some .overflow
    else none
  else if Fits (op.exact a.toInt b.toInt) then none else some .overflow

def CheckedOp.outcome (op : CheckedOp) (a b : Word) : Except TrapKind Word :=
  match op.failure a b with
  | some kind => .error kind
  | none => .ok (BitVec.ofInt 64 (op.exact a.toInt b.toInt))

/-- The Even public model observes success/failure but not the diagnostic. -/
def CheckedOp.eval (op : CheckedOp) (a b : Word) : Option Word :=
  (op.outcome a b).toOption

def CheckedOp.atRow (op : CheckedOp) (site : RowSite) (a b : Word) : Outcome :=
  (op.outcome a b).mapError (Located.mk site)

theorem CheckedOp.error (op : CheckedOp) (a b : Word) (kind : TrapKind) :
    op.outcome a b = .error kind ↔ op.failure a b = some kind := by
  unfold outcome
  split <;> simp_all

theorem CheckedOp.zeroDivisor (op : CheckedOp) (a b : Word) :
    op.outcome a b = .error .zeroDivisor ↔ op.division = true ∧ b = 0 := by
  rw [CheckedOp.error]
  cases op <;> simp [failure, division] <;> split <;> simp_all <;> split <;> simp_all

theorem CheckedOp.overflow (op : CheckedOp) (a b : Word) :
    op.outcome a b = .error .overflow ↔
      if op.division then b ≠ 0 ∧ a = BitVec.intMin 64 ∧ b = -1
      else ¬ Fits (op.exact a.toInt b.toInt) := by
  rw [CheckedOp.error]
  cases op with
  | add | sub | mul =>
    simp only [failure, division, Bool.false_eq_true, if_false]
    split <;> simp_all
  | div | rem =>
    simp only [failure, division, if_true]
    by_cases hz : b = 0
    · simp [hz]
    · by_cases ho : a = BitVec.intMin 64 ∧ b = -1
      · rw [if_neg hz, if_pos ho]
        exact ⟨fun _ => ⟨hz, ho⟩, fun _ => rfl⟩
      · rw [if_neg hz, if_neg ho]
        exact ⟨fun h => by contradiction, fun h => (ho h.2).elim⟩

-- Prove bounds constructively rather than importing the classical bitvector
-- division lemmas. The width is fixed and the signed quotient is T-rounded.
private theorem posFits (m : Nat) (h : m < 2^63) : Fits (m : Int) :=
  ⟨Int.le_trans (by decide : -(2^63 : Int) ≤ 0) (Int.ofNat_nonneg m), Int.ofNat_lt.mpr h⟩

private theorem negFits (m : Nat) (h : m ≤ 2^63) : Fits (-(m : Int)) :=
  ⟨Int.neg_le_neg (Int.ofNat_le.mpr h),
    Int.lt_of_le_of_lt (Int.neg_le_neg (Int.ofNat_nonneg m)) (by decide)⟩

private theorem magnitudeBound (m : Nat) (h : Fits (-(m : Int))) : m ≤ 2^63 :=
  Int.ofNat_le.mp (by simpa only [Int.neg_neg] using Int.neg_le_neg h.1)

private theorem wordFits (w : Word) : Fits w.toInt := by
  unfold BitVec.toInt
  split
  next h =>
    apply posFits
    omega
  next h =>
    have lo : 2^63 ≤ w.toNat := by omega
    exact ⟨Int.sub_le_sub_right (Int.ofNat_le.mpr lo) _,
      Int.lt_trans (Int.sub_lt_sub_right (Int.ofNat_lt.mpr w.isLt) _) (by decide)⟩

private theorem signedDivFits (x y : Int) (hx : Fits x)
    (ordinary : ¬ (x = -(2^63 : Int) ∧ y = -1)) : Fits (x.tdiv y) := by
  cases x with
  | ofNat m =>
    have hm : m < 2^63 := Int.ofNat_lt.mp hx.2
    cases y with
    | ofNat n => exact posFits _ (Nat.lt_of_le_of_lt (Nat.div_le_self m n) hm)
    | negSucc n => exact negFits _ (Nat.le_trans (Nat.div_le_self m (n+1)) (Nat.le_of_lt hm))
  | negSucc m =>
    have hm := magnitudeBound (m+1) hx
    cases y with
    | ofNat n => exact negFits _ (Nat.le_trans (Nat.div_le_self (m+1) n) hm)
    | negSucc n =>
      apply posFits
      by_cases hn : n = 0
      · subst n
        change (m+1) / 1 < 2^63
        rw [Nat.div_one]
        apply Nat.lt_of_le_of_ne hm
        intro e
        apply ordinary
        constructor
        · change -((m+1 : Nat) : Int) = -(2^63 : Int)
          rw [e]
          rfl
        · rfl
      · exact Nat.lt_of_lt_of_le (Nat.div_lt_self (by omega) (by omega)) hm

private theorem signedRemFits (x y : Int) (hx : Fits x) : Fits (x.tmod y) := by
  cases x with
  | ofNat m =>
    have hm : m < 2^63 := Int.ofNat_lt.mp hx.2
    cases y with
    | ofNat n => exact posFits _ (Nat.lt_of_le_of_lt (Nat.mod_le m n) hm)
    | negSucc n => exact posFits _ (Nat.lt_of_le_of_lt (Nat.mod_le m (n+1)) hm)
  | negSucc m =>
    have hm := magnitudeBound (m+1) hx
    cases y with
    | ofNat n => exact negFits _ (Nat.le_trans (Nat.mod_le (m+1) n) hm)
    | negSucc n => exact negFits _ (Nat.le_trans (Nat.mod_le (m+1) (n+1)) hm)

theorem CheckedOp.exactFits (op : CheckedOp) (a b : Word)
    (ok : op.failure a b = none) : Fits (op.exact a.toInt b.toInt) := by
  cases op with
  | add | sub | mul => simpa [failure, division] using ok
  | div =>
    apply signedDivFits _ _ (wordFits a)
    rintro ⟨ha, hb⟩
    have ha' : a = BitVec.intMin 64 := BitVec.eq_of_toInt_eq (ha.trans (by decide))
    have hb' : b = -1 := BitVec.eq_of_toInt_eq (hb.trans (by decide))
    subst a
    subst b
    contradiction
  | rem => exact signedRemFits _ _ (wordFits a)

#print axioms wordFits
#print axioms signedDivFits
#print axioms signedRemFits

theorem CheckedOp.normal (op : CheckedOp) (a b w : Word) :
    op.outcome a b = .ok w ↔
      op.failure a b = none ∧ w.toInt = op.exact a.toInt b.toInt := by
  unfold outcome
  cases h : op.failure a b with
  | some kind => simp
  | none =>
    have fits := op.exactFits a b h
    have exactValue := BitVec.toInt_ofInt_eq_self (w := 64) (by decide) fits.1 fits.2
    simp only [true_and, Except.ok.injEq]
    constructor
    · intro eq; rw [← eq]; exact exactValue
    · intro eq; exact BitVec.eq_of_toInt_eq (exactValue.trans eq.symm)

/-- A certificate records strict sequencing, with the identity of each
    checked row retained even when its result is discarded. -/
inductive CheckedExpr where
  | arg (i : Nat)
  | lit (v : Word)
  | bin (op : Bin) (a b : CheckedExpr)
  | checked (site : RowSite) (op : CheckedOp) (a b : CheckedExpr)
  | seq (first result : CheckedExpr)
  deriving Repr, DecidableEq

def liftBinary (op : Word → Word → Outcome) (a b : Outcome) : Outcome :=
  a.bind fun x => b.bind fun y => op x y

def CheckedExpr.eval (ρ : Nat → Outcome) : CheckedExpr → Outcome
  | .arg i => ρ i
  | .lit v => .ok v
  | .bin op a b => liftBinary (fun x y => .ok (op.eval x y)) (a.eval ρ) (b.eval ρ)
  | .checked site op a b => liftBinary (op.atRow site) (a.eval ρ) (b.eval ρ)
  | .seq a b => (a.eval ρ).bind fun _ => b.eval ρ

/-- A repeated pure expression cannot give a different result or trap identity. -/
def CheckedExpr.sequence (a b : CheckedExpr) : CheckedExpr :=
  if a = b then b else .seq a b

theorem CheckedExpr.eval_sequence (ρ : Nat → Outcome) (a b : CheckedExpr) :
    (a.sequence b).eval ρ = (a.eval ρ).bind (fun _ => b.eval ρ) := by
  unfold sequence
  split
  next h => subst b; cases a.eval ρ <;> rfl
  next => rfl

inductive Stmt (n : Nat) where
  | scalar (i : Instr n)
  | checked (site : RowSite) (dst : Fin n) (op : CheckedOp) (left : Option (Fin n)) (right : Fin n)
  | call (dst : Fin n) (target : Nat) (args : List (Fin n))

structure Function where
  name : String
  arity : Nat
  size : Nat
  code : List (Stmt size)
  result : Fin size

def mapFrame (f : α → β) (s : Slots n α) : Slots n β := fun i => (s i).map f

theorem map_set (f : α → β) (s : Slots n α) (i : Fin n) (v : Option α) :
    mapFrame f (setSlot s i v) = setSlot (mapFrame f s) i (v.map f) := by
  funext j
  by_cases h : j = i <;> simp [mapFrame, setSlot, h]

theorem map_put (f : α → β) (s : Slots n α) (i : Fin n) (v : α) :
    (put s i v).map (mapFrame f) = put (mapFrame f s) i (f v) := by
  cases h : s i <;> simp [mapFrame, put, h, map_set]

private theorem map_step (f : α → β)
    (litA : Word → α) (binA : Bin → α → α → α)
    (litB : Word → β) (binB : Bin → β → β → β)
    (hlit : ∀ w, f (litA w) = litB w)
    (hbin : ∀ op a b, f (binA op a b) = binB op (f a) (f b))
    (s : Slots n α) (i : Instr n) :
    (step litA binA s i).map (mapFrame f) =
      step litB binB (mapFrame f s) i := by
  cases i with
  | lit d v => rw [step, step, ← hlit]; exact map_put _ _ _ _
  | copy d a => cases h : s a <;> simp [step, mapFrame, h, map_put]
  | transfer d a => cases h : s a <;> simp [step, mapFrame, h, map_put, map_set]
  | assign a d =>
    by_cases eq : a = d
    · simp [step, eq]
    · cases h : s a <;> simp [step, eq, mapFrame, h, map_put, map_set]
  | binary d op a b =>
    by_cases eq : b = a
    · subst b
      cases h : s a <;> simp [step, setSlot, mapFrame, h]
    · cases ha : s a <;> cases hb : s b <;>
        simp [step, mapFrame, ha, hb, map_put, map_set, setSlot, eq, hbin]
  | drop a => cases h : s a <;> simp [step, mapFrame, h, map_set]

/-- Consuming the same caller slot twice fails, even for two Copy parameters. -/
def takeArgs (s : Slots n α) : List (Fin n) → Option (List α × Slots n α)
  | [] => some ([], s)
  | i :: is => do
    let x ← s i
    let (xs, rest) ← takeArgs (setSlot s i none) is
    return (x :: xs, rest)

def fresh (n : Nat) (args : List α) : Slots n α := fun i => args[i.val]?

/-- Parameter order and the entire residual caller frame commute with substitution. -/
theorem argument_substitution (f : α → β) (s : Slots n α) (args : List (Fin n)) :
    (takeArgs s args).map (fun (xs, rest) => (xs.map f, mapFrame f rest)) =
      takeArgs (mapFrame f s) args := by
  induction args generalizing s with
  | nil => rfl
  | cons i is ih =>
    simp only [takeArgs, mapFrame]
    cases h : s i with
    | none => simp [h]
    | some x =>
      dsimp only [Bind.bind, Option.bind, Option.map]
      rw [show (setSlot (mapFrame f s) i none) = mapFrame f (setSlot s i none) from
        (map_set f s i none).symm, ← ih]
      cases takeArgs (setSlot s i none) is <;> rfl

/-- Unary negation has one real operand, with an implicit zero on the left.
    The binary case consumes exactly its two real operands, in order. -/
def takeChecked (lit : Word → α) (s : Slots n α) (a : Option (Fin n))
    (b : Fin n) : Option ((α × α) × Slots n α) := do
  let (xs, rest) ← takeArgs s (a.toList ++ [b])
  match a, xs with
  | none, [y] => some ((lit 0, y), rest)
  | some _, [x,y] => some ((x,y), rest)
  | _, _ => none

private theorem checked_substitution (f : α → β) (litA : Word → α) (litB : Word → β)
    (hlit : ∀ w, f (litA w) = litB w) (s : Slots n α) (a : Option (Fin n)) (b : Fin n) :
    (takeChecked litA s a b).map (fun (p, rest) => ((f p.1, f p.2), mapFrame f rest)) =
      takeChecked litB (mapFrame f s) a b := by
  unfold takeChecked
  rw [← argument_substitution]
  cases takeArgs s (a.toList ++ [b]) with
  | none => rfl
  | some pair =>
    obtain ⟨xs, rest⟩ := pair
    cases a <;> cases xs with
    | nil => rfl
    | cons x xs =>
      cases xs with
      | nil => simp [hlit]
      | cons y ys => cases ys <;> rfl

theorem frame_substitution (f : α → β) (args : List α) :
    mapFrame f (fresh n args) = fresh n (args.map f) := by
  funext i
  simp [mapFrame, fresh, List.getElem?_map]

def finish (r : Fin n) (s : Slots n α) : Option α :=
  if cleanReturn s r then s r else none

/-- The outer Option refuses malformed frames or unsupported operations.
    The payload algebra can separately represent a checked overflow. -/
structure Algebra (α : Type) where
  lit : Word → α
  bin : Bin → α → α → α
  checked : RowSite → CheckedOp → α → α → Option α
  seq : α → α → α

def runCodeWith (alg : Algebra α) (invoke : Nat → List α → Option α)
    (r : Fin n) (s : Slots n α) : List (Stmt n) → Option α
  | [] => finish r s
  | .scalar i :: code => do runCodeWith alg invoke r (← step alg.lit alg.bin s i) code
  | .checked site d op a b :: code => do
    let ((x,y), rest) ← takeChecked alg.lit s a b
    let v ← alg.checked site op x y
    let t ← put rest d v
    return alg.seq v (← runCodeWith alg invoke r t code)
  | .call d g args :: code => do
    let (xs, rest) ← takeArgs s args
    let v ← invoke g xs
    let t ← put rest d v
    return alg.seq v (← runCodeWith alg invoke r t code)

def total (lit : Word → α) (bin : Bin → α → α → α) : Algebra α :=
  ⟨lit, bin, fun _ _ _ _ => none, fun _ b => b⟩

abbrev runCode {n : Nat} (lit : Word → α) (bin : Bin → α → α → α) :=
  @runCodeWith α n (total lit bin)

structure Hom (f : α → β) (a : Algebra α) (b : Algebra β) : Prop where
  lit : ∀ w, f (a.lit w) = b.lit w
  bin : ∀ op x y, f (a.bin op x y) = b.bin op (f x) (f y)
  checked : ∀ site op x y, (a.checked site op x y).map f = b.checked site op (f x) (f y)
  seq : ∀ x y, f (a.seq x y) = b.seq (f x) (f y)

private theorem map_code (f : α → β) (a : Algebra α) (b : Algebra β) (hom : Hom f a b)
    (sym : Nat → List α → Option α) (con : Nat → List β → Option β)
    (h : ∀ g xs, (sym g xs).map f = con g (xs.map f))
    (r : Fin n) (s : Slots n α) (code : List (Stmt n)) :
    (runCodeWith a sym r s code).map f =
      runCodeWith b con r (mapFrame f s) code := by
  induction code generalizing s with
  | nil =>
    have hc : cleanReturn (mapFrame f s) r = cleanReturn s r := by
      unfold cleanReturn
      congr 1
      funext i
      cases h : s i <;> simp [mapFrame, h]
    simp only [runCodeWith, finish, hc]
    split <;> rfl
  | cons op code ih =>
    cases op with
    | scalar i =>
      simp only [runCodeWith, ← map_step f a.lit a.bin b.lit b.bin hom.lit hom.bin]
      cases step a.lit a.bin s i with
      | none => rfl
      | some t => exact ih t
    | checked site d op l r' =>
      simp only [runCodeWith, ← checked_substitution f a.lit b.lit hom.lit]
      cases takeChecked a.lit s l r' with
      | none => rfl
      | some pair =>
        obtain ⟨⟨x,y⟩, rest⟩ := pair
        simp only [Bind.bind, Option.bind, Option.map]
        rw [← hom.checked]
        cases a.checked site op x y with
        | none => rfl
        | some v =>
          simp only [Option.map, Option.bind]
          rw [← map_put]
          cases put rest d v with
          | none => rfl
          | some t =>
            simp only [Option.map, Option.bind, ← ih]
            cases runCodeWith a sym r t code <;> simp [hom.seq]
    | call d g args =>
      simp only [runCodeWith, ← argument_substitution]
      cases takeArgs s args with
      | none => rfl
      | some pair =>
        obtain ⟨xs, rest⟩ := pair
        dsimp only [Bind.bind, Option.bind, Option.map]
        rw [← h]
        cases sym g xs with
        | none => rfl
        | some v =>
          dsimp only [Bind.bind, Option.bind, Option.map]
          rw [← map_put]
          cases put rest d v with
          | none => rfl
          | some t =>
            simp only [Option.map, Option.bind, ← ih]
            cases runCodeWith a sym r t code <;> simp [hom.seq]

/-- Depth comes from the file's function count. A cycle or unresolved edge
    is refused by closedGraph before the public text witness runs. -/
def runWith (alg : Algebra α) (fs : List Function) :
    Nat → Nat → List α → Option α
  | 0, _, _ => none
  | depth + 1, idx, xs => do
    let fn ← fs[idx]?
    guard (xs.length == fn.arity && fn.arity ≤ fn.size)
    runCodeWith alg (runWith alg fs depth) fn.result (fresh fn.size xs) fn.code

abbrev run (lit : Word → α) (bin : Bin → α → α → α) := runWith (total lit bin)

theorem result_agreement_with (f : α → β) (a : Algebra α) (b : Algebra β) (hom : Hom f a b)
    (fs : List Function) (depth idx : Nat) (xs : List α) :
    (runWith a fs depth idx xs).map f = runWith b fs depth idx (xs.map f) := by
  induction depth generalizing idx xs with
  | zero => rfl
  | succ k ih =>
    simp only [runWith, List.length_map]
    cases h : fs[idx]? with
    | none => rfl
    | some fn =>
      dsimp only [Bind.bind, Option.bind]
      by_cases ha : (xs.length == fn.arity && decide (fn.arity ≤ fn.size)) = true
      · simp [guard, ha, ← frame_substitution f, map_code f a b hom _ _ ih]
      · simp [guard, ha]

/-- Independent concrete frames and symbolic frames agree, including refusal.
    Every call invokes the target on a fresh frame; only its result is written
    into the caller left over after left-to-right argument consumption. -/
theorem result_agreement (ρ : Nat → Word) (fs : List Function) (depth idx : Nat) (xs : List Expr) :
    (run Expr.lit Expr.bin fs depth idx xs).map (Expr.eval ρ) =
      run id Bin.eval fs depth idx (xs.map (Expr.eval ρ)) :=
  result_agreement_with _ _ _ ⟨fun _ => rfl, fun _ _ _ => rfl,
    fun _ _ _ _ => rfl, fun _ _ => rfl⟩ fs depth idx xs

def symbolicChecked : Algebra CheckedExpr :=
  ⟨.lit, .bin, fun site op x y => some (.checked site op x y), CheckedExpr.sequence⟩

/-- On structurally admitted finite pure code, a failed checked operation
    propagates through the strict result sequence, even if its slot is dropped.
    Outer none is structural refusal; the payload names the first trap or value. -/
def concreteChecked : Algebra Outcome :=
  ⟨.ok, fun op => liftBinary (fun x y => .ok (op.eval x y)),
    fun site op x y => some (liftBinary (op.atRow site) x y), fun x y => x.bind fun _ => y⟩

theorem checked_result_agreement (ρ : Nat → Outcome) (fs : List Function)
    (depth idx : Nat) (xs : List CheckedExpr) :
    (runWith symbolicChecked fs depth idx xs).map (CheckedExpr.eval ρ) =
      runWith concreteChecked fs depth idx (xs.map (CheckedExpr.eval ρ)) :=
  result_agreement_with _ _ _ ⟨fun _ => rfl, fun _ _ _ => rfl, fun _ _ _ _ => rfl,
    CheckedExpr.eval_sequence ρ⟩ fs depth idx xs

/-- A distinct concrete execution: on a trap stop before writing the
    destination or executing the continuation. Outer none is refusal. -/
private def resumeChecked (s : Slots n Word) (d : Fin n) (v : Outcome)
    (k : Slots n Word → Option Outcome) : Option Outcome :=
  match v with
  | .error trap => some (.error trap)
  | .ok w => do k (← put s d w)

def strictCode (invoke : Nat → List Word → Option Outcome)
    (r : Fin n) (s : Slots n Word) : List (Stmt n) → Option Outcome
  | [] => (finish r s).map Except.ok
  | .scalar i :: code => do strictCode invoke r (← step id Bin.eval s i) code
  | .checked site d op a b :: code => do
    let ((x,y), rest) ← takeChecked id s a b
    resumeChecked rest d (op.atRow site x y) (fun t => strictCode invoke r t code)
  | .call d g args :: code => do
    let (xs, rest) ← takeArgs s args
    let v ← invoke g xs
    resumeChecked rest d v (fun t => strictCode invoke r t code)

/-- A failing row discards its continuation, even if that continuation would
    be refused structurally. No destination write or later call is performed. -/
theorem strict_checked_failure (invoke : Nat → List Word → Option Outcome)
    (r : Fin n) (s retained : Slots n Word) (site : RowSite) (d : Fin n)
    (op : CheckedOp) (a : Option (Fin n)) (b : Fin n) (x y : Word)
    (rest : List (Stmt n)) (trap : Trap)
    (taken : takeChecked id s a b = some ((x,y), retained))
    (failed : op.atRow site x y = .error trap) :
    strictCode invoke r s (.checked site d op a b :: rest) = some (.error trap) := by
  simp [strictCode, taken, failed, resumeChecked]

/-- A callee's first failure is retained, rather than relabeled at the call. -/
theorem strict_call_failure (invoke : Nat → List Word → Option Outcome)
    (r : Fin n) (s retained : Slots n Word) (d : Fin n) (g : Nat)
    (args : List (Fin n)) (xs : List Word) (rest : List (Stmt n)) (trap : Trap)
    (taken : takeArgs s args = some (xs, retained))
    (failed : invoke g xs = some (.error trap)) :
    strictCode invoke r s (.call d g args :: rest) = some (.error trap) := by
  simp [strictCode, taken, failed, resumeChecked]

def runStrict (fs : List Function) : Nat → Nat → List Word → Option Outcome
  | 0, _, _ => none
  | depth + 1, idx, xs => do
    let fn ← fs[idx]?
    guard (xs.length == fn.arity && fn.arity ≤ fn.size)
    strictCode (runStrict fs depth) fn.result (fresh fn.size xs) fn.code

private theorem strict_resume (s : Slots n Word) (d : Fin n) (v out : Outcome)
    (k : Slots n (Outcome) → Option Outcome)
    (strict : Slots n Word → Option Outcome)
    (ih : ∀ t w, k (mapFrame Except.ok t) = some w → strict t = some w)
    (ok : (do
      let t ← put (mapFrame Except.ok s) d v
      let w ← k t
      return v.bind fun _ => w) = some out) :
    resumeChecked s d v strict = some out := by
  cases v with
  | error trap =>
    cases ht : put (mapFrame Except.ok s) d (.error trap) with
    | none => simp [ht] at ok
    | some t =>
      cases hw : k t with
      | none => simp [ht, hw] at ok
      | some w => simpa [resumeChecked, ht, hw, Except.bind] using ok
  | ok v =>
    rw [← map_put Except.ok s d v] at ok
    cases ht : put s d v with
    | none => simp [ht] at ok
    | some t =>
      have h : k (mapFrame Except.ok t) = some out := by simpa [ht, Except.bind] using ok
      simpa [resumeChecked, ht] using ih t out h

private theorem strict_code_agreement
    (con : Nat → List (Outcome) → Option Outcome)
    (strict : Nat → List Word → Option Outcome)
    (callee : ∀ g xs w, con g (xs.map Except.ok) = some w → strict g xs = some w)
    (r : Fin n) (s : Slots n Word) (code : List (Stmt n)) (out : Outcome)
    (ok : runCodeWith concreteChecked con r (mapFrame Except.ok s) code = some out) :
    strictCode strict r s code = some out := by
  induction code generalizing s out with
  | nil =>
    have hc : cleanReturn (mapFrame (Except.ok : Word → Outcome) s) r = cleanReturn s r := by
      unfold cleanReturn
      congr 1
      funext i
      cases h : s i <;> simp [mapFrame, h]
    simp only [runCodeWith, strictCode, finish, hc, mapFrame] at ok ⊢
    split <;> simp_all
  | cons inst code ih =>
    cases inst with
    | scalar i =>
      have hm := map_step (Except.ok : Word → Outcome) id Bin.eval
        concreteChecked.lit concreteChecked.bin (fun _ => rfl) (fun _ _ _ => rfl) s i
      simp only [runCodeWith, ← hm] at ok
      cases ht : step id Bin.eval s i with
      | none => simp [ht] at ok
      | some t => exact (by simpa [strictCode, ht] using ih t out (by simpa [ht, Except.bind] using ok))
    | checked site d op a b =>
      simp only [runCodeWith, ← checked_substitution Except.ok id concreteChecked.lit (fun _ => rfl)] at ok
      cases ha : takeChecked id s a b with
      | none => simp [ha] at ok
      | some pair =>
        obtain ⟨⟨x,y⟩, rest⟩ := pair
        have result := strict_resume rest d (op.atRow site x y) out
          (fun t => runCodeWith concreteChecked con r t code)
          (fun t => strictCode strict r t code) ih (by simpa [ha, concreteChecked, liftBinary, Except.bind] using ok)
        simpa [strictCode, ha] using result
    | call d g args =>
      simp only [runCodeWith, ← argument_substitution] at ok
      cases ha : takeArgs s args with
      | none => simp [ha] at ok
      | some pair =>
        obtain ⟨xs, rest⟩ := pair
        simp only [ha, Option.map, Bind.bind, Option.bind] at ok
        cases hv : con g (xs.map Except.ok) with
        | none => simp [hv] at ok
        | some v =>
          have result := strict_resume rest d v out
            (fun t => runCodeWith concreteChecked con r t code)
            (fun t => strictCode strict r t code) ih (by simpa [hv, concreteChecked] using ok)
          simpa [strictCode, ha, callee g xs v hv] using result

/-- A structurally successful certificate cannot mask a real trap. The
    strict evaluator agrees and never executes rows after that trap. -/
theorem strict_result_agreement (fs : List Function) (depth idx : Nat)
    (xs : List Word) (out : Outcome)
    (ok : runWith concreteChecked fs depth idx (xs.map Except.ok) = some out) :
    runStrict fs depth idx xs = some out := by
  induction depth generalizing idx xs out with
  | zero => simp [runWith] at ok
  | succ k ih =>
    cases hf : fs[idx]? with
    | none => simp [runWith, hf] at ok
    | some fn =>
      by_cases ha : xs.length = fn.arity ∧ fn.arity ≤ fn.size
      · simp [runWith, hf, ha, guard, ← frame_substitution] at ok
        simpa [runStrict, hf, ha, guard] using
          strict_code_agreement _ _ ih fn.result (fresh fn.size xs) fn.code out ok
      · simp [runWith, hf, ha, guard, failure] at ok

#print axioms strict_checked_failure
#print axioms strict_call_failure
#print axioms strict_result_agreement

/-- All call targets must resolve along every path within |functions| frames.
    The bound follows from having distinct vertices on an acyclic path and
    does not depend on source ordering. Empty-argument entry wrappers are allowed. -/
def reachable (fs : List Function) : Nat → Nat → Bool
  | 0, _ => false
  | depth + 1, idx =>
    match fs[idx]? with
    | none => false
    | some fn => fn.code.all fun
      | .scalar _ | .checked .. => true
      | .call _ target _ => reachable fs depth target

def closedGraph (fs : List Function) : Bool :=
  (List.range fs.length).all (reachable fs fs.length)

#print axioms CheckedOp.zeroDivisor
#print axioms CheckedOp.overflow
#print axioms CheckedOp.exactFits
#print axioms CheckedOp.normal
#print axioms checked_result_agreement
end Vva.Calls
