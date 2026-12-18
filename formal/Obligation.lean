/-!
The standalone must-consume slice, projected onto the locals of one call frame.
Slot numbers are the checked IR local indices. Each full slot owns a single
obligation. A shell still needs ordinary root cleanup, but no longer owns one.
Unrelated locals, payload values, loans and arithmetic are erased; this checker
can be composed with ordinary admission, not substituted for it.
-/
namespace Obligation

structure State where
  whole : List Nat := []
  shell : List Nat := []
  deriving Repr, DecidableEq

def State.entry (params : List Nat) : State := ⟨params, []⟩

private def without (xs : List Nat) (i : Nat) : List Nat :=
  xs.filter (· != i)

private def available (s : State) (i : Nat) : Bool :=
  !(s.whole.contains i || s.shell.contains i)

inductive Op where
  | fresh (dst : Nat)
  | move (src dst : Nat)
  | assign (src dst : Nat)
  | payload (src : Nat)
  | drop (src : Nat)
  | dropIf (src : Nat)
  | dropField (src : Nat) (conditional : Bool)
  | callArg (src : Nat)
  | ret (src : Option Nat)
  | trap | nop
  | replacePayload | intrinsicToken | nestedToken | borrowToken | dynToken | copyToken
  deriving Repr, DecidableEq

private def moved (s : State) (src dst : Nat) : State :=
  {s with whole := dst :: without s.whole src}

/-- One concrete path. Ordinary `read move` consumes before `put`; `assign`
checks destination absence before consuming its source. Adopted tokens arise
only at parameters, construction, or direct-call results. A call projects to
one `callArg` per marked argument followed by `fresh` for a marked result. -/
def step (s : State) : Op → Option State
  | .fresh d =>
    if available s d then some {s with whole := d :: s.whole} else none
  | .move x d =>
    if x ∈ s.whole ∧ (x = d ∨ available s d) then some (moved s x d) else none
  | .assign x d =>
    if x ∈ s.whole ∧ available s d then some (moved s x d) else none
  | .payload x =>
    if x ∈ s.whole then some ⟨without s.whole x, x :: s.shell⟩ else none
  | .drop x =>
    if x ∈ s.shell ∧ x ∉ s.whole then some {s with shell := without s.shell x} else none
  | .dropIf x =>
    if x ∉ s.whole then some {s with shell := without s.shell x} else none
  | .dropField x cond =>
    if cond ∧ x ∈ s.shell ∧ x ∉ s.whole then some s else none
  | .callArg x =>
    if x ∈ s.whole then some {s with whole := without s.whole x} else none
  | .ret none =>
    if s.whole.isEmpty && s.shell.isEmpty then some {} else none
  | .ret (some x) =>
    if x ∈ s.whole ∧ (without s.whole x).isEmpty ∧ s.shell.isEmpty then some {} else none
  | .trap | .nop => some s
  | .replacePayload | .intrinsicToken | .nestedToken | .borrowToken | .dynToken | .copyToken => none

/-- Follow one particular token. Equal type, a fresh constructor and tokens in
other locals cannot stand in for it. A whole local move changes its identity's
location; a direct-call handoff, returned ownership and exact payload move
are the only ways its frame-local obligation is settled. -/
def nextOwner (i : Nat) : Op → Nat
  | .move x d | .assign x d => if i = x then d else i
  | _ => i

def settles (i : Nat) : Op → Prop
  | .callArg x | .payload x | .ret (some x) => i = x
  | _ => False

private theorem without_mem {xs : List Nat} {x i : Nat} :
    i ∈ without xs x ↔ i ∈ xs ∧ i ≠ x := by simp [without]

private theorem in_nonempty {xs : List Nat} {i : Nat} (h : i ∈ xs) : ¬ xs.isEmpty := by
  cases xs <;> simp_all

/-- Persistence at a single row, independently of the number of other tokens. -/
theorem step_accounts {s t : State} {op : Op} {i : Nat}
    (h : step s op = some t) (owns : i ∈ s.whole) :
    settles i op ∨ nextOwner i op ∈ t.whole := by
  cases op with
  | fresh d =>
    simp only [step] at h
    split at h
    · cases h
      exact Or.inr (List.mem_cons_of_mem _ owns)
    · contradiction
  | move x d | assign x d =>
    simp only [step] at h
    split at h
    · cases h
      apply Or.inr
      by_cases e : i = x <;> simp [nextOwner, moved, without_mem, owns, e]
    · contradiction
  | payload x | callArg x =>
    simp only [step] at h
    split at h
    · cases h
      by_cases e : i = x
      · exact Or.inl e
      · exact Or.inr (without_mem.mpr ⟨owns,e⟩)
    · contradiction
  | drop x | dropIf x | dropField x c =>
    simp only [step] at h
    split at h
    · cases h
      exact Or.inr owns
    · contradiction
  | ret x =>
    cases x with
    | none =>
      simp only [step] at h
      split at h <;> simp_all [in_nonempty owns]
    | some x =>
      simp only [step] at h
      split at h
      next ok =>
        by_cases e : i = x
        · exact Or.inl e
        · have kept : i ∈ without s.whole x := without_mem.mpr ⟨owns,e⟩
          exact False.elim (in_nonempty kept ok.2.1)
      next => simp_all
  | _ => simp_all [step, settles, nextOwner]

private theorem move_injective_on_live {s : State} {src dst i j : Nat}
    (safe : src = dst ∨ available s dst = true) (left : i ∈ s.whole)
    (right : j ∈ s.whole) (diff : i ≠ j) :
    (if i = src then dst else i) ≠ (if j = src then dst else j) := by
  rcases safe with rfl | free
  · by_cases a : i = src <;> by_cases b : j = src <;> simp_all
  · have unused : dst ∉ s.whole := by
      simp [available] at free
      exact free.1
    by_cases a : i = src <;> by_cases b : j = src <;>
      simp_all <;> intro eqn <;> simp_all

/-- Two distinct obligations cannot silently merge into one during a local
transfer. This uses the destination occupancy guard independently of cleanup. -/
theorem step_separates {s t : State} {op : Op} {i j : Nat}
    (admit : step s op = some t) (left : i ∈ s.whole) (right : j ∈ s.whole)
    (diff : i ≠ j) : nextOwner i op ≠ nextOwner j op := by
  cases op with
  | move x d =>
    simp only [step] at admit
    split at admit
    next ok => exact move_injective_on_live ok.2 left right diff
    next => contradiction
  | assign x d =>
    simp only [step] at admit
    split at admit
    next ok => exact move_injective_on_live (Or.inr ok.2) left right diff
    next => contradiction
  | _ => exact diff

/-- The checker admitted each reached row of this path. Only a return can
finish a normal path. A trap can terminate execution with outstanding tokens. -/
inductive Normal : State → List Op → Prop where
  | exit (admit : step s (.ret src) = some t) : Normal s [.ret src]
  | more (admit : step s op = some t) (continues : op ≠ .trap)
      (nonreturn : ∀ x, op ≠ .ret x) (rest : Normal t ops) : Normal s (op :: ops)

/-- The witness records the first row discharging or transferring the tracked
obligation out of this frame. Until then follow the exact local through moves. -/
inductive Accounted : Nat → List Op → Prop where
  | here (h : settles i op) : Accounted i (op :: ops)
  | later (h : Accounted (nextOwner i op) ops) : Accounted i (op :: ops)

private theorem returned_empty {s t : State} {x : Option Nat}
    (h : step s (.ret x) = some t) : t.whole = [] := by
  cases x <;> simp only [step] at h <;> split at h <;> cases h <;> rfl

/-- Applies to an arbitrary suffix starting with an outstanding token, including
the suffix immediately after a constructor or direct-call result. -/
theorem normal_accounts {s : State} {ops : List Op} (run : Normal s ops) :
    ∀ i ∈ s.whole, Accounted i ops := by
  induction run with
  | exit admit =>
    intro i hi
    apply Accounted.here
    exact (step_accounts admit hi).resolve_right (by simp [returned_empty admit])
  | more admit _ _ _ ih =>
    intro i hi
    rcases step_accounts admit hi with released | carried
    · exact Accounted.here released
    · exact Accounted.later (ih _ carried)

private def isReturn : Op → Bool
  | .ret _ => true
  | _ => false

/-- Executable gate for a decoded finite normal path. -/
def checkPath (s : State) : List Op → Bool
  | [] => false
  | op :: ops =>
    match step s op with
    | none => false
    | some next =>
      if op = .trap then false
      else if isReturn op then ops.isEmpty else checkPath next ops

theorem checkPath_normal {s : State} {ops : List Op}
    (h : checkPath s ops = true) : Normal s ops := by
  induction ops generalizing s with
  | nil => simp [checkPath] at h
  | cons op rest ih =>
    cases e : step s op with
    | none => simp [checkPath, e] at h
    | some t =>
      simp only [checkPath, e] at h
      split at h
      · contradiction
      next active =>
        split at h
        next terminal =>
          have empty : rest = [] := by simpa using h
          subst rest
          cases op <;> simp_all [isReturn]
          exact Normal.exit e
        next nonterminal =>
          apply Normal.more e active _ (ih h)
          intro x eqn
          simp [eqn, isReturn] at nonterminal

theorem checkedPath_accounts {s : State} {ops : List Op}
    (h : checkPath s ops = true) : ∀ i ∈ s.whole, Accounted i ops :=
  normal_accounts (checkPath_normal h)

/-- A reached prefix before termination. This exposes any token created in the
middle of a successful run, even when the initial frame owned none. -/
inductive Prefix : State → List Op → State → Prop where
  | nil : Prefix s [] s
  | cons (admit : step s op = some t) (active : op ≠ .trap)
      (nonreturn : ∀ x, op ≠ .ret x) (rest : Prefix t ops u) : Prefix s (op :: ops) u

theorem normal_suffix {s t : State} {pre tail : List Op} (reached : Prefix s pre t)
    (ok : checkPath s (pre ++ tail) = true) : checkPath t tail = true := by
  induction reached with
  | nil => exact ok
  | @cons s op t _ _ admit active nonreturn _ ih =>
    have nr : isReturn op = false := by cases op <;> simp_all [isReturn]
    apply ih
    simpa [checkPath, admit, active, nr] using ok

theorem every_live_token {s t : State} {pre tail : List Op} {i : Nat}
    (ok : checkPath s (pre ++ tail) = true) (reached : Prefix s pre t)
    (owns : i ∈ t.whole) : Accounted i tail :=
  checkedPath_accounts (normal_suffix reached ok) i owns

#print axioms step_separates
#print axioms every_live_token
#print axioms checkedPath_accounts
#print axioms step_accounts
#print axioms normal_accounts

end Obligation
