import SemByteStorage
import LowerParamIR

/-! Complete-file selection of one straight-line checked-i64 function and its
guarded source cuts. The reader consumes the complete canonical IR (full-file
`Bundle.parse`, primitive types, every selected row through the shared
`IRStep.decodeRows`) and independently parses the located function header,
every `@[F/]L:C` operation location and the quoted source table (blueprint
§3.1): the function's default file, each operation's optional file override,
and membership of every file index in the complete source table.
The symbolic walk derives cuts, path predicates and terminal leaves from the
decoded rows; each derived cut carries an actual `PointFacts.Reach`
derivation under `IRStepConcrete.Edge` for every valuation satisfying its
path predicate. No producer list of rows, liveness or successes is used. -/
namespace Vva.SemByte
open IRStep

structure Site where
  functionId : Nat
  pc : Nat
  file : Nat
  line : Nat
  column : Nat
  deriving DecidableEq, Repr

/-- `sites` carry the effective file `override.getD defaultFile` (the native
`source_base` of a selected ordinary program is 0); `defaultFile` and
`fileOverrides` keep the header default and the per-operation overrides apart. -/
structure Function where
  functionId : Nat
  params : Nat
  program : Program
  sites : List Site
  sources : List String
  defaultFile : Nat
  fileOverrides : List (Option Nat)
  deriving DecidableEq, Repr

inductive SourceExit where
  | returned (value : Word)
  | overflow (site : Site)
  deriving DecidableEq, Repr

/-! ## Reader -/

/-- Canonical positive decimal: no sign, no leading zero. -/
def canonicalPositive (s : String) : Option Nat := do
  let c :: _ := s.toList | none
  guard (c ≠ '0')
  let n ← Input.decimal s.toList
  guard (0 < n)
  return n

/-- Canonical nonnegative decimal: no sign, no leading zero. -/
def canonicalNat (s : String) : Option Nat :=
  match s.toList with
  | ['0'] => some 0
  | '0' :: _ => none
  | [] => none
  | cs => Input.decimal cs

/-- `@[F/]L:C`, exactly as the canonical writer prints it: an optional
canonical file override, then canonical positive line and column. -/
def parseLocation (loc : String) : Option (Option Nat × Nat × Nat) := do
  let '@' :: cs := loc.toList | none
  let (file, rest) ← match Input.splitChar '/' (String.mk cs) with
    | [lc] => some (none, lc)
    | [f, lc] => (canonicalNat f).map fun n => (some n, lc)
    | _ => none
  let [line, col] := Input.splitChar ':' rest | none
  return (file, ← canonicalPositive line, ← canonicalPositive col)

/-- `fn NAME PARAMS 3 [file F]`: the default file, 0 when absent. The writer
prints `file F` only for F ≠ 0. `test`, `from` and every other flag refuse. -/
def parseHeader (header : String) : Option (Nat × Nat) :=
  match Input.words header with
  | ["fn", _, count, "3"] => (Input.decimal count.toList).map fun n => (n, 0)
  | ["fn", _, count, "3", "file", f] =>
    match Input.decimal count.toList, canonicalNat f with
    | some n, some file => if file = 0 then none else some (n, file)
    | _, _ => none
  | _ => none

def isSourceRow (row : String) : Bool := (Input.words row).head? == some "source"

/-- The complete quoted source table: the `source "PATH"` rows directly after
the version line, in order. No other row may be a source row. -/
def sourceTable (rows : List String) : Option (List String) := do
  let "velvalia-ir 1" :: rest := rows | none
  let sources := rest.takeWhile isSourceRow
  -- Character lists, not `String.startsWith`: kernel reduction must decide it.
  guard (sources.all fun r =>
    "source \"".toList.isPrefixOf r.toList && r.toList.getLast? == some '"' && r.length > 9)
  guard (rows.countP isSourceRow = sources.length)
  return sources

def isLocalRow (row : String) : Bool := (Input.words row).head? == some "local"

/-- Rows of the first fragment: literal, copy, move/assign, drop, checked i64
addition and return. Anything else in the selected body refuses. -/
def rowOK : IRStep.Instr → Bool
  | .op (.literal _ _) | .op (.copy _ _) | .op (.move _ _ _) | .op (.drop _) => true
  | .op (.arith _ _ _ .add) => true
  | .ret _ => true
  | _ => false

def decodeFunction (rows : List String) (functionId : Nat) : Option Function := do
  let sources ← sourceTable rows
  let table ← Bundle.parse rows
  let header :: rest ← table.bodies[functionId]? | none
  let (params, defaultFile) ← parseHeader header
  guard (0 < params ∧ params ≤ 6)
  let (decls, body) := rest.span isLocalRow
  let ds ← decls.mapM LowerParamIR.scalarDecl
  guard (params ≤ ds.length)
  let located ← body.mapM fun row => do
    let loc :: op := Input.words row | none
    return (← parseLocation loc, op)
  let code ← IRStep.decodeRows ds (located.map Prod.snd)
  guard (located.length = code.length)
  let overrides := located.map fun ((file, _, _), _) => file
  -- Every file index, default and override, names a row of the quoted table.
  guard (defaultFile < sources.length)
  guard (overrides.all fun o => o.all (· < sources.length))
  guard (ds.all (fun d => d.id == 3 && d.ty == .i64))
  guard (code.all rowOK)
  let sites := located.zipIdx.map fun (((file, line, column), _), pc) =>
    (⟨functionId, pc, file.getD defaultFile, line, column⟩ : Site)
  return ⟨functionId, params, ⟨.vector, ds, code⟩, sites, sources, defaultFile, overrides⟩

/-! ## Symbolic slots -/

abbrev SVal := Ty × Expr
abbrev Slots := List (Option SVal)

def value (ρ : Inputs) (v : SVal) : IRStepConcrete.Val := .word v.1 (evalExpr ρ v.2) .plain
def slotsOf (ρ : Inputs) (xs : Slots) : IRStepConcrete.Slots := xs.map (Option.map (value ρ))
def get (xs : Slots) (i : Nat) : Option SVal := xs[i]?.join
def take (xs : Slots) (i : Nat) : Option Slots := do
  let _ ← get xs i
  return xs.set i none
def vacant (xs : Slots) (d : Nat) : Bool := match xs[d]? with | some none => true | _ => false
def put (xs : Slots) (d : Nat) (v : SVal) : Option Slots :=
  if vacant xs d then some (xs.set d (some v)) else none

def mkConcrete (ρ : Inputs) (xs : Slots) (out : IRStepConcrete.Outcome) : IRStepConcrete.Concrete :=
  ⟨slotsOf ρ xs, none, false, out⟩

theorem slots_get (ρ : Inputs) (xs : Slots) (i : Nat) :
    (slotsOf ρ xs)[i]?.join = (get xs i).map (value ρ) := by
  simp [slotsOf, get, List.getElem?_map, Option.bind_map, Option.map_bind, Function.comp_def]

theorem get_sound (ρ : Inputs) (xs : Slots) (out) (i : Nat) :
    (mkConcrete ρ xs out).get i = (get xs i).map (value ρ) := slots_get ρ xs i

theorem slots_set (ρ : Inputs) (xs : Slots) (i : Nat) (v : Option SVal) :
    slotsOf ρ (xs.set i v) = (slotsOf ρ xs).set i (v.map (value ρ)) := by
  simp [slotsOf, List.map_set]

theorem vacant_sound (ρ : Inputs) (xs : Slots) (i : Nat) :
    IRStepConcrete.vacant (slotsOf ρ xs) i = vacant xs i := by
  cases h : xs[i]? with
  | none => simp [vacant, IRStepConcrete.vacant, slotsOf, List.getElem?_map, h]
  | some v => cases v <;> simp [vacant, IRStepConcrete.vacant, slotsOf, List.getElem?_map, h]

theorem put_sound {xs d v ys} (h : put xs d v = some ys) (ρ : Inputs) :
    IRStepConcrete.put (slotsOf ρ xs) d (value ρ v) = some (slotsOf ρ ys) := by
  unfold put at h
  split at h
  · cases h; simp_all [IRStepConcrete.put, vacant_sound, slots_set]
  · contradiction

theorem take_sound {xs a ys} (h : take xs a = some ys) (ρ : Inputs) :
    IRStepConcrete.take (slotsOf ρ xs) a = some (slotsOf ρ ys) := by
  cases hg : get xs a with
  | none => simp [take, hg] at h
  | some v =>
    simp [take, hg] at h
    cases h
    change ((slotsOf ρ xs)[a]?.join.bind (fun _ => some ((slotsOf ρ xs).set a none))) = _
    rw [slots_get, hg]
    simp [slots_set]

theorem no_loans (ρ : Inputs) (xs : Slots) (base : Nat) (exclusive : Bool) :
    (slotsOf ρ xs).any (IRStepConcrete.loanOf base exclusive) = false := by
  induction xs with
  | nil => rfl
  | cons v rest ih => cases v <;> simp [slotsOf, IRStepConcrete.loanOf, value, ih] at *

theorem hasLoan_none (ρ : Inputs) (xs : Slots) (out) (base : Nat) :
    IRStepConcrete.hasLoan (mkConcrete ρ xs out) base = false := no_loans ρ xs base false

theorem hasExclusive_none (ρ : Inputs) (xs : Slots) (out) (base : Nat) :
    IRStepConcrete.hasExclusive (mkConcrete ρ xs out) base = false := no_loans ρ xs base true

/-! ## Guarded cuts -/

structure Guard where
  left : Expr
  right : Expr
  fits : Bool
  deriving DecidableEq, Repr

def PathHolds (ρ : Inputs) (guards : List Guard) : Prop :=
  ∀ g ∈ guards, fitsAdd ρ g.left g.right = g.fits

inductive CutKind where
  | running
  | trap
  | returned (value : Expr)
  deriving DecidableEq, Repr

structure GuardedCut where
  cutId : Nat
  pc : Nat
  slots : Slots
  guards : List Guard
  kind : CutKind
  deriving DecidableEq, Repr

def outcomeOf (ρ : Inputs) : CutKind → IRStepConcrete.Outcome
  | .running => .running
  | .trap => .trapped .arithmetic
  | .returned e => .returned (evalExpr ρ e)

def GuardedCut.state (q : GuardedCut) (ρ : Inputs) : IRStepConcrete.Concrete :=
  mkConcrete ρ q.slots (outcomeOf ρ q.kind)

def cutTarget (f : Function) (q : GuardedCut) : Nat :=
  match q.kind with
  | .running => q.pc
  | .trap => trapPC f.program q.pc
  | .returned _ => returnPC f.program

def GuardedCut.isLeaf (q : GuardedCut) : Bool := q.kind != .running

/-! ## Source entry and executions -/

def abiLoc (i : Nat) : Loc := LowerParamIR.abi i

def startSlots (f : Function) (args : Fin f.params → Word) : IRStepConcrete.Slots :=
  f.program.locals.zipIdx.map fun (decl, i) =>
    if h : i < f.params then some (.word decl.ty (args ⟨i, h⟩) .plain) else none

/-- pc 0, parameter slots hold the arbitrary argument words in order, other
slots are empty, no backing or loans, running. -/
def IRStart (f : Function) (args : Fin f.params → Word) (pc : Nat)
    (s : IRStepConcrete.Concrete) : Prop :=
  pc = 0 ∧ s = ⟨startSlots f args, none, false, .running⟩

abbrev IRReach (f : Function) (args : Fin f.params → Word) :=
  PointFacts.Reach (IRStart f args) (IRStepConcrete.Edge f.program)

def argumentsFromInputs (f : Function) (ρ : Inputs) : Fin f.params → Word :=
  fun i => ρ (abiLoc i.val)

def ArgsAgree (f : Function) (args : Fin f.params → Word) (ρ : Inputs) : Prop :=
  ∀ i : Fin f.params, ρ (abiLoc i.val) = args i

def IRReachCut (f : Function) (args : Fin f.params → Word) (ρ : Inputs) (q : GuardedCut) : Prop :=
  IRReach f args (cutTarget f q) (q.state ρ)

def TerminalExit (f : Function) (q : Nat) (s : IRStepConcrete.Concrete) : SourceExit → Prop
  | .returned w => s.outcome = .returned w
  | .overflow site => s.outcome = .trapped .arithmetic ∧
      ∃ pc, q = trapPC f.program pc ∧ f.sites[pc]? = some site

/-- An actual concrete derivation from `IRStart` to the returned or
arithmetic-trap terminal with its originating site. -/
def IRExecution (f : Function) (args : Fin f.params → Word) (exit : SourceExit) : Prop :=
  ∃ q s, IRReach f args q s ∧ TerminalExit f q s exit

def SrcSound (f : Function) (q : GuardedCut) : Prop :=
  ∀ args ρ, ArgsAgree f args ρ → PathHolds ρ q.guards → IRReachCut f args ρ q

/-! ## Proof-carrying symbolic rows -/

open IRStepConcrete (inspect require)

def RowSound (f : Function) (pc : Nat) (xs : Slots) (row : IRStep.Instr) (target : Nat)
    (ys : Slots) (kind : CutKind) (cond : Inputs → Prop) : Prop :=
  ∀ ρ, cond ρ → ∃ t, IRStepConcrete.Executes f.program pc (mkConcrete ρ xs .running) row t ∧
    t.target = target ∧ t.post = mkConcrete ρ ys (outcomeOf ρ kind)

def transfer (f : Function) (pc : Nat) (xs : Slots) :
    (row : IRStep.Instr) → Option {ys : Slots // RowSound f pc xs row (pc+1) ys .running (fun _ => True)}
  | .op (.literal d n) => do
    let ⟨decl, hd⟩ ← inspect f.program.locals[d]?
    let ⟨isI64⟩ ← require (decl.ty = .i64)
    let ⟨ys, out⟩ ← inspect (put xs d (.i64, .literal (BitVec.ofNat 64 n)))
    return ⟨ys, by
      intro ρ _
      refine ⟨_, .literal hd (by simp [isI64, Ty.scalar]) ?_, rfl, rfl⟩
      simpa [isI64, value, evalExpr] using put_sound out ρ⟩
  | .op (.copy d a) => do
    let ⟨v, read⟩ ← inspect (get xs a)
    let ⟨copyable⟩ ← require (v.1.copyable = true)
    let ⟨ys, out⟩ ← inspect (put xs d v)
    return ⟨ys, by
      intro ρ _
      refine ⟨_, .copy (v := value ρ v) (by simp [get_sound, read]) copyable
        (hasExclusive_none ρ xs _ a) (put_sound out ρ), rfl, rfl⟩⟩
  | .op (.drop a) => do
    let ⟨v, read⟩ ← inspect (get xs a)
    let ⟨ys, consumed⟩ ← inspect (take xs a)
    return ⟨ys, by
      intro ρ _
      exact ⟨_, .drop (v := value ρ v) (by simp [get_sound, read])
        (hasLoan_none ρ xs _ a) (take_sound consumed ρ), rfl, rfl⟩⟩
  | .op (.move d a assign) => do
    let ⟨v, read⟩ ← inspect (get xs a)
    let ⟨ys, consumed⟩ ← inspect (take xs a)
    let ⟨decl, hd⟩ ← inspect f.program.locals[d]?
    let ⟨typed⟩ ← require (v.1 = decl.ty)
    match live : get xs d with
    | none => do
      let ⟨zs, out⟩ ← inspect (put ys d v)
      return ⟨zs, by
        intro ρ _
        refine ⟨_, .moveInit (v := value ρ v) (xs := slotsOf ρ ys)
          (hasLoan_none ρ xs _ a) (hasLoan_none ρ xs _ d)
          (by simp [get_sound, read]) (take_sound consumed ρ) hd typed
          (Or.inr (by simp [get_sound, live]))
          (by simpa [IRStepConcrete.movedSlots, IRStepConcrete.isVector, value] using put_sound out ρ),
          rfl, rfl⟩⟩
    | some old =>
      if h : assign = true then do
        let ⟨oldTyped⟩ ← require (old.1 = decl.ty)
        let ⟨mutable⟩ ← require (decl.mutable = true)
        let ⟨writable⟩ ← require (decl.ty.overwritable = true)
        return ⟨ys.set d (some v), by
          intro ρ _
          subst h
          refine ⟨_, .assign (v := value ρ v) (old := value ρ old) (xs := slotsOf ρ ys)
            (hasLoan_none ρ xs _ a) (hasLoan_none ρ xs _ d)
            (by simp [get_sound, read]) (take_sound consumed ρ) hd typed oldTyped
            (by simp [get_sound, live]) mutable writable, rfl, ?_⟩
          simp [IRStepConcrete.normal, mkConcrete, outcomeOf, slots_set, IRStepConcrete.movedSlots,
            IRStepConcrete.isVector, value]⟩
      else none
  | _ => none

theorem i64_add_word (x y : Word) :
    BitVec.ofInt 64 (mathArith .add (wordInt .i64 x) (wordInt .i64 y)) = x + y := by
  have h := Vva.LowerArith.signed_add_result x y
  simp only [Vva.LowerArith.add64] at h
  simp [mathArith, wordInt, h]

structure AddRow (f : Function) (pc : Nat) (xs : Slots) (row : IRStep.Instr) where
  left : Expr
  right : Expr
  ys : Slots
  normal : RowSound f pc xs row (pc+1) ys .running (fun ρ => fitsAdd ρ left right = true)
  trap : RowSound f pc xs row (trapPC f.program pc) xs .trap (fun ρ => fitsAdd ρ left right = false)

def addition (f : Function) (pc : Nat) (xs : Slots) : (row : IRStep.Instr) → Option (AddRow f pc xs row)
  | .op (.arith d a b .add) => do
    let ⟨l, hl⟩ ← inspect (get xs a)
    let ⟨r, hr⟩ ← inspect (get xs b)
    let ⟨decl, hd⟩ ← inspect f.program.locals[d]?
    let ⟨isI64⟩ ← require (decl.ty = .i64 ∧ l.1 = .i64 ∧ r.1 = .i64)
    let ⟨ws, consumed⟩ ← inspect (do let ys ← take xs a; take ys b)
    let ⟨empty⟩ ← require (vacant ws d = true)
    let ⟨ys, out⟩ ← inspect (put ws d (.i64, .add64 l.2 r.2))
    have two : ∀ ρ, IRStepConcrete.takeTwo (slotsOf ρ xs) a b = some (slotsOf ρ ws) := by
      intro ρ
      cases ht : take xs a with
      | none => simp [ht] at consumed
      | some mid =>
        simp only [ht, Option.some_bind] at consumed
        simp [IRStepConcrete.takeTwo, take_sound ht ρ, take_sound consumed ρ]
    some ⟨l.2, r.2, ys,
      by
        intro ρ fits
        have lv : (mkConcrete ρ xs .running).get a = some (.word decl.ty (evalExpr ρ l.2) .plain) := by
          rw [get_sound, hl]; simp [value, isI64.1, isI64.2.1]
        have rv : (mkConcrete ρ xs .running).get b = some (.word decl.ty (evalExpr ρ r.2) .plain) := by
          rw [get_sound, hr]; simp [value, isI64.1, isI64.2.2]
        refine ⟨_, .arith hd (by simp [isI64.1, Ty.scalar]) lv rv (two ρ) ?_ ?_, rfl, rfl⟩
        · simpa [fitsAdd, isI64.1, mathArith, wordInt] using fits
        · rw [isI64.1, i64_add_word]
          simpa [isI64.1, value, evalExpr, IRStep.Stamp.combine] using put_sound out ρ,
      by
        intro ρ fails
        have lv : (mkConcrete ρ xs .running).get a = some (.word decl.ty (evalExpr ρ l.2) .plain) := by
          rw [get_sound, hl]; simp [value, isI64.1, isI64.2.1]
        have rv : (mkConcrete ρ xs .running).get b = some (.word decl.ty (evalExpr ρ r.2) .plain) := by
          rw [get_sound, hr]; simp [value, isI64.1, isI64.2.2]
        refine ⟨_, .arithTrap hd (by simp [isI64.1, Ty.scalar]) lv rv (two ρ)
          (by rw [vacant_sound]; exact empty) ?_, rfl, rfl⟩
        simpa [fitsAdd, isI64.1, mathArith, wordInt] using fails⟩
  | _ => none

def retRow (f : Function) (pc : Nat) (xs : Slots) :
    (row : IRStep.Instr) → Option {pair : Slots × Expr //
      RowSound f pc xs row (returnPC f.program) pair.1 (.returned pair.2) (fun _ => True)}
  | .ret a => do
    let ⟨v, read⟩ ← inspect (get xs a)
    let ⟨typed⟩ ← require (v.1 = .i64)
    let ⟨ys, consumed⟩ ← inspect (take xs a)
    let ⟨empty⟩ ← require (ys.all Option.isNone = true)
    return ⟨(ys, v.2), by
      intro ρ _
      refine ⟨_, .ret (w := evalExpr ρ v.2) (tag := .plain) ?_ (take_sound consumed ρ) ?_ rfl, rfl, rfl⟩
      · simp [get_sound, read, value, typed]
      · simpa [slotsOf, List.all_map, Function.comp_def] using empty⟩
  | _ => none

/-! ## The walk -/

theorem edge_of_row {f : Function} {pc : Nat} {xs ys : Slots} {row : IRStep.Instr} {target kind cond}
    (code : f.program.code[pc]? = some row) (sound : RowSound f pc xs row target ys kind cond)
    (ρ : Inputs) (h : cond ρ) :
    IRStepConcrete.Edge f.program pc (mkConcrete ρ xs .running) target (mkConcrete ρ ys (outcomeOf ρ kind)) := by
  obtain ⟨t, exec, tt, tp⟩ := sound ρ h
  exact ⟨t, ⟨rfl, row, code, exec⟩, tt.symm, tp.symm⟩

abbrev Cert (f : Function) := {q : GuardedCut // SrcSound f q}

structure Running (f : Function) where
  cut : GuardedCut
  running : cut.kind = .running
  sound : SrcSound f cut

theorem path_append {ρ gs g} : PathHolds ρ (gs ++ [g]) ↔ PathHolds ρ gs ∧ fitsAdd ρ g.left g.right = g.fits := by
  simp [PathHolds, List.mem_append, or_imp, forall_and]

theorem path_snoc {ρ : Inputs} {gs : List Guard} {l r : Expr} {b : Bool}
    (h : PathHolds ρ (gs ++ [⟨l, r, b⟩])) : PathHolds ρ gs ∧ fitsAdd ρ l r = b :=
  path_append.mp h

theorem step_sound {f : Function} (r : Running f) {row target ys kind cond guards}
    (code : f.program.code[r.cut.pc]? = some row)
    (sound : RowSound f r.cut.pc r.cut.slots row target ys kind cond)
    (pc' : Nat) (htarget : target = cutTarget f ⟨0, pc', ys, guards, kind⟩)
    (hguards : ∀ ρ, PathHolds ρ guards → PathHolds ρ r.cut.guards ∧ cond ρ) (cutId : Nat) :
    SrcSound f ⟨cutId, pc', ys, guards, kind⟩ := by
  intro args ρ agree holds
  obtain ⟨prev, c⟩ := hguards ρ holds
  have before := r.sound args ρ agree prev
  have e := edge_of_row code sound ρ c
  unfold IRReachCut cutTarget at before
  rw [r.running] at before
  unfold IRReachCut
  have tgt : cutTarget f ⟨cutId, pc', ys, guards, kind⟩ = target := by
    rw [htarget]; rfl
  rw [tgt]
  exact .step before (by simpa [GuardedCut.state, r.running, outcomeOf] using e)

def postCut (f : Function) (r : Running f) {row : IRStep.Instr}
    (hc : f.program.code[r.cut.pc]? = some row) {ys : Slots}
    (sound : RowSound f r.cut.pc r.cut.slots row (r.cut.pc + 1) ys .running (fun _ => True))
    (next : Nat) : Running f :=
  ⟨⟨next, r.cut.pc + 1, ys, r.cut.guards, .running⟩, rfl,
    step_sound (guards := r.cut.guards) r hc sound (r.cut.pc + 1) rfl
      (fun _ h => ⟨h, trivial⟩) next⟩

def normalCut (f : Function) (r : Running f) {row : IRStep.Instr}
    (hc : f.program.code[r.cut.pc]? = some row) (add : AddRow f r.cut.pc r.cut.slots row)
    (next : Nat) : Running f :=
  ⟨⟨next, r.cut.pc + 1, add.ys, r.cut.guards ++ [⟨add.left, add.right, true⟩], .running⟩, rfl,
    step_sound (guards := r.cut.guards ++ [⟨add.left, add.right, true⟩]) r hc add.normal
      (r.cut.pc + 1) rfl (fun _ h => path_snoc h) next⟩

def trapCut (f : Function) (r : Running f) {row : IRStep.Instr}
    (hc : f.program.code[r.cut.pc]? = some row) (add : AddRow f r.cut.pc r.cut.slots row)
    (next : Nat) : Cert f :=
  ⟨⟨next, r.cut.pc, r.cut.slots, r.cut.guards ++ [⟨add.left, add.right, false⟩], .trap⟩,
    step_sound (guards := r.cut.guards ++ [⟨add.left, add.right, false⟩]) r hc add.trap
      r.cut.pc rfl (fun _ h => path_snoc h) next⟩

def retCut (f : Function) (r : Running f) {row : IRStep.Instr}
    (hc : f.program.code[r.cut.pc]? = some row) {ys : Slots} {e : Expr}
    (sound : RowSound f r.cut.pc r.cut.slots row (returnPC f.program) ys (.returned e) (fun _ => True))
    (next : Nat) : Cert f :=
  ⟨⟨next, r.cut.pc, ys, r.cut.guards, .returned e⟩,
    step_sound (guards := r.cut.guards) r hc sound r.cut.pc rfl (fun _ h => ⟨h, trivial⟩) next⟩

def walk (f : Function) : Nat → Nat → Running f → Option (List (Cert f))
  | 0, _, _ => none
  | fuel + 1, next, r =>
    match hc : f.program.code[r.cut.pc]? with
    | none => none
    | some row =>
      match transfer f r.cut.pc r.cut.slots row with
      | some ⟨_, sound⟩ =>
        let post := postCut f r hc sound next
        (walk f fuel (next + 1) post).map (⟨post.cut, post.sound⟩ :: ·)
      | none =>
        match addition f r.cut.pc r.cut.slots row with
        | some add =>
          let normal := normalCut f r hc add next
          (walk f fuel (next + 2) normal).map
            (fun rest => ⟨normal.cut, normal.sound⟩ :: trapCut f r hc add (next + 1) :: rest)
        | none =>
          match retRow f r.cut.pc r.cut.slots row with
          | some ⟨_, sound⟩ => some [retCut f r hc sound next]
          | none => none

def initialSlots (f : Function) : Slots :=
  f.program.locals.zipIdx.map fun (decl, i) =>
    if i < f.params then some (decl.ty, .input (abiLoc i)) else none

theorem initial_state (f : Function) (args : Fin f.params → Word) (ρ : Inputs)
    (agree : ArgsAgree f args ρ) :
    mkConcrete ρ (initialSlots f) .running = ⟨startSlots f args, none, false, .running⟩ := by
  simp only [mkConcrete, slotsOf, initialSlots, startSlots, List.map_map]
  congr 1
  apply List.map_congr_left
  intro ⟨decl, i⟩ _
  by_cases h : i < f.params
  · simp [h, value, evalExpr, agree ⟨i, h⟩]
  · simp [h]

def entryCut (f : Function) : Running f :=
  ⟨⟨0, 0, initialSlots f, [], .running⟩, rfl, by
    intro args ρ agree _
    exact .entry ⟨rfl, by simpa [GuardedCut.state, outcomeOf] using initial_state f args ρ agree⟩⟩

def certCuts (f : Function) : Option (List (Cert f)) :=
  (walk f f.program.code.length 1 (entryCut f)).map (⟨(entryCut f).cut, (entryCut f).sound⟩ :: ·)

/-- The complete derived cut census in fixed order. -/
def sourceCuts (f : Function) : List GuardedCut :=
  match certCuts f with
  | some cs => cs.map Subtype.val
  | none => []

def terminalPaths (f : Function) : List GuardedCut := (sourceCuts f).filter GuardedCut.isLeaf

/-- Finite grammar, slot discipline and source structure: every row is in the
fragment, 1–6 i64 parameters, and the walk reaches its first return. -/
def supportedB (f : Function) : Bool :=
  decide (0 < f.params ∧ f.params ≤ 6) && f.program.code.all rowOK &&
    f.program.locals.all (fun d => d.ty == .i64) && (certCuts f).isSome

def Supported (f : Function) : Prop := supportedB f = true

theorem ir_path_sound (f : Function) (_supported : Supported f)
    (rho : Inputs) (q : GuardedCut)
    (member : q ∈ sourceCuts f)
    (holds : PathHolds rho q.guards) :
    IRReachCut f (argumentsFromInputs f rho) rho q := by
  unfold sourceCuts at member
  split at member
  · obtain ⟨c, _, same⟩ := List.mem_map.mp member
    subst same
    exact c.property _ rho (fun _ => rfl) holds
  · simp at member

/-! ## Complete first-failure partition -/

theorem path_prefix {ρ : Inputs} {gs hs : List Guard} (pre : gs <+: hs) (h : PathHolds ρ hs) :
    PathHolds ρ gs := fun g member => h g (pre.subset member)

def LeafCover (ρ : Inputs) (out : List GuardedCut) : Prop :=
  ∃ leaf ∈ out, leaf.isLeaf = true ∧ PathHolds ρ leaf.guards ∧
    ∀ o ∈ out, o.isLeaf = true → PathHolds ρ o.guards → o = leaf

theorem walk_facts (f : Function) : ∀ (fuel next : Nat) (r : Running f) (out : List (Cert f)),
    walk f fuel next r = some out →
    (∀ c ∈ out, r.cut.guards <+: c.val.guards) ∧
    (∀ ρ, PathHolds ρ r.cut.guards → LeafCover ρ (out.map Subtype.val))
  | 0, _, _, _, h => by simp [walk] at h
  | fuel + 1, next, r, out, h => by
    unfold walk at h
    split at h
    · simp at h
    · rename_i row hc
      split at h
      · rename_i ys sound _
        cases hw : walk f fuel (next + 1) (postCut f r hc sound next) with
        | none => simp [hw] at h
        | some rest =>
          dsimp only at h
          rw [hw] at h
          obtain rfl := Option.some.inj h
          obtain ⟨pre, cover⟩ := walk_facts f fuel (next + 1) _ rest hw
          refine ⟨?_, ?_⟩
          · intro c member
            cases List.mem_cons.mp member with
            | inl same => subst same; exact List.prefix_refl _
            | inr tail => exact pre c tail
          · intro ρ holds
            obtain ⟨leaf, lm, isLeaf, lh, uniq⟩ := cover ρ holds
            refine ⟨leaf, List.mem_cons_of_mem _ lm, isLeaf, lh, ?_⟩
            intro o om ol oh
            cases List.mem_cons.mp om with
            | inl same => subst same; simp [postCut, GuardedCut.isLeaf] at ol
            | inr tail => exact uniq o tail ol oh
      · split at h
        · rename_i add _
          cases hw : walk f fuel (next + 2) (normalCut f r hc add next) with
          | none => simp [hw] at h
          | some rest =>
            dsimp only at h
            rw [hw] at h
            obtain rfl := Option.some.inj h
            obtain ⟨pre, cover⟩ := walk_facts f fuel (next + 2) _ rest hw
            have normalPre : r.cut.guards <+: (normalCut f r hc add next).cut.guards :=
              List.prefix_append _ _
            refine ⟨?_, ?_⟩
            · intro c member
              simp only [List.mem_cons] at member
              rcases member with same | same | tail
              · subst same; exact normalPre
              · subst same; exact List.prefix_append _ _
              · exact normalPre.trans (pre c tail)
            · intro ρ holds
              cases hb : fitsAdd ρ add.left add.right with
              | true =>
                have nh : PathHolds ρ (normalCut f r hc add next).cut.guards :=
                  path_append.mpr ⟨holds, hb⟩
                obtain ⟨leaf, lm, isLeaf, lh, uniq⟩ := cover ρ nh
                refine ⟨leaf, by simp only [List.map_cons]; exact List.mem_cons_of_mem _ (List.mem_cons_of_mem _ lm),
                  isLeaf, lh, ?_⟩
                intro o om ol oh
                simp only [List.map_cons, List.mem_cons] at om
                rcases om with same | same | tail
                · subst same; simp [normalCut, GuardedCut.isLeaf] at ol
                · subst same
                  have := (path_snoc oh).2
                  simp [hb] at this
                · exact uniq o tail ol oh
              | false =>
                refine ⟨(trapCut f r hc add (next + 1)).val, by simp, by simp [trapCut, GuardedCut.isLeaf],
                  path_append.mpr ⟨holds, hb⟩, ?_⟩
                intro o om ol oh
                simp only [List.map_cons, List.mem_cons] at om
                rcases om with same | same | tail
                · subst same; simp [normalCut, GuardedCut.isLeaf] at ol
                · exact same
                · obtain ⟨c, cm, ce⟩ := List.mem_map.mp tail
                  subst ce
                  have := (path_snoc (path_prefix (pre c cm) oh)).2
                  simp [hb] at this
        · split at h
          · rename_i ys e sound _
            simp only [Option.some.injEq] at h
            subst h
            refine ⟨?_, ?_⟩
            · intro c member
              simp only [List.mem_singleton] at member
              subst member; exact List.prefix_refl _
            · intro ρ holds
              refine ⟨(retCut f r hc sound next).val, by simp, by simp [retCut, GuardedCut.isLeaf], holds, ?_⟩
              intro o om _ _
              simpa using om
          · simp at h

theorem ir_paths_cover (f : Function) (supported : Supported f) (rho : Inputs) :
    ∃ leaf,
      leaf ∈ terminalPaths f ∧
      PathHolds rho leaf.guards ∧
      ∀ other,
        other ∈ terminalPaths f →
        PathHolds rho other.guards →
        other = leaf := by
  have some : (certCuts f).isSome = true := by
    simp only [Supported, supportedB, Bool.and_eq_true] at supported
    exact supported.2
  cases hw : walk f f.program.code.length 1 (entryCut f) with
  | none => simp [certCuts, hw] at some
  | some rest =>
    obtain ⟨_, cover⟩ := walk_facts f _ 1 (entryCut f) rest hw
    obtain ⟨leaf, lm, isLeaf, lh, uniq⟩ := cover rho (by simp [entryCut, PathHolds])
    have cuts : sourceCuts f = (entryCut f).cut :: rest.map Subtype.val := by
      simp [sourceCuts, certCuts, hw]
    refine ⟨leaf, List.mem_filter.mpr ⟨by rw [cuts]; exact List.mem_cons_of_mem _ lm, isLeaf⟩, lh, ?_⟩
    intro other om oh
    have om' := List.mem_filter.mp om
    rw [cuts] at om'
    cases List.mem_cons.mp om'.1 with
    | inl e =>
      have := om'.2
      rw [e] at this
      simp [entryCut, GuardedCut.isLeaf] at this
    | inr t => exact uniq other t om'.2 oh

/-! ## Determinism and terminal uniqueness of the source fragment -/

open IRStepConcrete in
theorem executes_det {p : Program} {pc : Nat} {s : Concrete} :
    ∀ {i : IRStep.Instr} {t₁ t₂ : Cut}, rowOK i = true → Executes p pc s i t₁ → Executes p pc s i t₂ →
      t₁ = t₂ := by
  intro i t₁ t₂ ok h₁ h₂
  cases h₁ <;> cases h₂ <;> simp_all [rowOK]

theorem edge_det {f : Function} (ok : f.program.code.all rowOK = true)
    {pc : Nat} {s : IRStepConcrete.Concrete} {q u q' u'}
    (e : IRStepConcrete.Edge f.program pc s q u) (e' : IRStepConcrete.Edge f.program pc s q' u') :
    q = q' ∧ u = u' := by
  obtain ⟨t, ⟨_, row, code, ex⟩, rfl, rfl⟩ := e
  obtain ⟨t', ⟨_, row', code', ex'⟩, rfl, rfl⟩ := e'
  have same : row = row' := Option.some.inj (code.symm.trans code')
  subst same
  have rok : rowOK row = true := List.all_eq_true.mp ok row (List.mem_of_getElem? code)
  have := executes_det rok ex ex'
  subst this
  exact ⟨rfl, rfl⟩

inductive Path {σ : Type} (edge : Nat → σ → Nat → σ → Prop) : Nat → σ → Nat → σ → Prop where
  | refl (p s) : Path edge p s p s
  | step {p s q t r u} : edge p s q t → Path edge q t r u → Path edge p s r u

theorem path_snoc' {σ : Type} {edge : Nat → σ → Nat → σ → Prop} {p s q t r u}
    (a : Path edge p s q t) (e : edge q t r u) : Path edge p s r u := by
  induction a with
  | refl => exact .step e (.refl _ _)
  | step e' _ ih => exact .step e' (ih e)

theorem reach_path {σ : Type} {start : Nat → σ → Prop} {edge : Nat → σ → Nat → σ → Prop} {p s}
    (h : PointFacts.Reach start edge p s) : ∃ p0 s0, start p0 s0 ∧ Path edge p0 s0 p s := by
  induction h with
  | entry h0 => exact ⟨_, _, h0, .refl _ _⟩
  | step _ e ih =>
    obtain ⟨p0, s0, h0, path⟩ := ih
    exact ⟨p0, s0, h0, path_snoc' path e⟩

theorem path_split {σ : Type} {edge : Nat → σ → Nat → σ → Prop}
    (det : ∀ p s q t q' t', edge p s q t → edge p s q' t' → q = q' ∧ t = t')
    {p s q t r u} (a : Path edge p s q t) (b : Path edge p s r u) :
    Path edge q t r u ∨ Path edge r u q t := by
  induction a generalizing r u with
  | refl => exact Or.inl b
  | step e tail ih =>
    cases b with
    | refl => exact Or.inr (.step e tail)
    | step e' rest =>
      obtain ⟨rfl, rfl⟩ := det _ _ _ _ _ _ e e'
      exact ih rest

theorem path_stuck {σ : Type} {edge : Nat → σ → Nat → σ → Prop} {p s q t}
    (stuck : ∀ q' t', ¬ edge p s q' t') (a : Path edge p s q t) : p = q ∧ s = t := by
  cases a with
  | refl => exact ⟨rfl, rfl⟩
  | step e _ => exact absurd e (stuck _ _)

theorem terminal_no_edge {f : Function} {pc : Nat} {s : IRStepConcrete.Concrete}
    (h : s.outcome ≠ .running) : ∀ q t, ¬ IRStepConcrete.Edge f.program pc s q t := by
  rintro q t ⟨_, ⟨running, _⟩, _⟩
  exact h running

theorem exit_not_running {f : Function} {q s exit} (h : TerminalExit f q s exit) :
    s.outcome ≠ .running := by
  cases exit with
  | returned w => intro e; simp only [TerminalExit] at h; rw [h] at e; contradiction
  | overflow site => intro e; simp only [TerminalExit] at h; rw [h.1] at e; contradiction

theorem ir_outcome_unique (f : Function) (supported : Supported f)
    (args : Fin f.params → Word) (left right : SourceExit)
    (first : IRExecution f args left)
    (second : IRExecution f args right) :
    left = right := by
  have ok : f.program.code.all rowOK = true := by
    simp only [Supported, supportedB, Bool.and_eq_true] at supported
    exact supported.1.1.2
  obtain ⟨q, s, reach, exit⟩ := first
  obtain ⟨q', s', reach', exit'⟩ := second
  obtain ⟨p0, s0, h0, path⟩ := reach_path reach
  obtain ⟨p1, s1, h1, path'⟩ := reach_path reach'
  obtain ⟨rfl, rfl⟩ := h0
  obtain ⟨rfl, rfl⟩ := h1
  have same : q = q' ∧ s = s' := by
    rcases path_split (edge := IRStepConcrete.Edge f.program)
        (fun _ _ _ _ _ _ e e' => edge_det ok e e') path path' with x | x
    · exact path_stuck (terminal_no_edge (exit_not_running exit)) x
    · obtain ⟨a, b⟩ := path_stuck (terminal_no_edge (exit_not_running exit')) x
      exact ⟨a.symm, b.symm⟩
  obtain ⟨rfl, rfl⟩ := same
  cases left <;> cases right <;> simp only [TerminalExit] at exit exit'
  · rw [exit] at exit'; cases exit'; rfl
  · rw [exit] at exit'; cases exit'.1
  · rw [exit.1] at exit'; cases exit'
  · obtain ⟨_, pc, hq, hs⟩ := exit
    obtain ⟨_, pc', hq', hs'⟩ := exit'
    have : pc = pc' := by
      simp only [trapPC] at hq hq'
      omega
    subst this
    rw [hs] at hs'
    cases hs'
    rfl

end Vva.SemByte
