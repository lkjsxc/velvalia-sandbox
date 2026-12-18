import SpatialPaths
import StructuredControl

namespace VecFieldLoan

/-- The borrow constructor represents exactly a mutable `deref field 0` borrow. -/
inductive Row where
  | fieldBorrow (holder parent : Nat)
  | intrinsic (name : String) (dst : Nat) (args : List Nat)
  | control (op : StructuredControl.Op)
  | ordinary
  deriving DecidableEq

def Row.controlOp : Row → StructuredControl.Op
  | .control op => op
  | _ => .plain

def controlEdges (rows : List Row) : Option (List (Nat × Nat)) :=
  StructuredControl.edges (rows.map Row.controlOp)

def Row.fallsThrough (jumps : List (Nat × Nat)) (pc : Nat) : Row → Prop
  | .control .else_ | .control (.break _) | .control (.continue _) | .control .stop => False
  | .control .end => ∀ dest, (pc, dest) ∉ jumps
  | _ => True

inductive Edge (rows : List Row) (jumps : List (Nat × Nat)) : Nat → Nat → Prop where
  | next {pc row} : rows[pc]? = some row → row.fallsThrough jumps pc → Edge rows jumps pc (pc + 1)
  | jump {source target} : (source, target) ∈ jumps → Edge rows jumps source target

def consumer (row : Row) (holder : Nat) : Bool :=
  match row with
  | .intrinsic "vec_push" _ [receiver, _] => receiver == holder
  | _ => false

/-- Applied only at a projected use of the special linear vector reference.
    This decision also runs when flow will never reach the borrow. -/
def admits (rows : List Row) (pc holder parent : Nat) : Bool :=
  decide (rows[pc]? = some (.fieldBorrow holder parent)) &&
    (rows[pc + 1]?).any (fun row => consumer row holder)

theorem unique_incoming {rows : List Row} {jumps : List (Nat × Nat)} {pc holder parent pred : Nat}
    (decoded : controlEdges rows = some jumps)
    (borrow : rows[pc]? = some (.fieldBorrow holder parent))
    (edge : Edge rows jumps pred (pc + 1)) : pred = pc := by
  cases edge with
  | next => rfl
  | jump edge =>
    obtain ⟨jump, matched⟩ := StructuredControl.decoded_jump decoded edge
    have same : jump.target.anchor = pc := Nat.add_right_cancel (congrArg Prod.snd matched)
    have target := StructuredControl.target_has_delimiter jump.target
    rw [same] at target
    simp [List.getElem?_map, borrow, Row.controlOp] at target

theorem incoming_edge {rows : List Row} {jumps : List (Nat × Nat)} {pc holder parent pred : Nat}
    (decoded : controlEdges rows = some jumps)
    (borrow : rows[pc]? = some (.fieldBorrow holder parent)) :
    Edge rows jumps pred (pc + 1) ↔ pred = pc := by
  constructor
  · exact unique_incoming decoded borrow
  · rintro rfl
    exact Edge.next borrow trivial

theorem unique_outgoing {rows : List Row} {jumps : List (Nat × Nat)} {pc holder parent succ : Nat}
    (decoded : controlEdges rows = some jumps)
    (borrow : rows[pc]? = some (.fieldBorrow holder parent))
    (edge : Edge rows jumps pc succ) : succ = pc + 1 := by
  cases edge with
  | next => rfl
  | jump edge =>
    obtain ⟨jump, matched⟩ := StructuredControl.decoded_jump decoded edge
    have same : jump.source.pc = pc := congrArg Prod.fst matched
    have source := StructuredControl.source_not_plain jump.source
    rw [same] at source
    simp [List.getElem?_map, borrow, Row.controlOp] at source

theorem exact_receiver {rows : List Row} {pc holder parent : Nat}
    (admitted : admits rows pc holder parent = true) : ∃ dst value,
    rows[pc + 1]? = some (.intrinsic "vec_push" dst [holder, value]) := by
  unfold admits at admitted
  rcases Bool.and_eq_true_iff.mp admitted with ⟨_, admitted⟩
  cases lookup : rows[pc + 1]? with
  | none => simp [lookup] at admitted
  | some row =>
    cases row <;> simp [lookup, consumer] at admitted
    case intrinsic name dst args =>
      split at admitted <;> simp_all

theorem protected_consumer {rows : List Row} {jumps : List (Nat × Nat)} {pc holder parent : Nat}
    (decoded : controlEdges rows = some jumps) (admitted : admits rows pc holder parent = true) :
    (∃ dst value, rows[pc + 1]? = some (.intrinsic "vec_push" dst [holder, value])) ∧
    (∀ pred, Edge rows jumps pred (pc + 1) ↔ pred = pc) := by
  have borrow : rows[pc]? = some (.fieldBorrow holder parent) :=
    of_decide_eq_true (Bool.and_eq_true_iff.mp admitted).1
  exact ⟨exact_receiver admitted, fun _ => incoming_edge decoded borrow⟩

structure Origin where
  owner : Nat
  fields : SpatialPaths.Fields

def Origin.overlaps (a b : Origin) : Bool :=
  a.owner == b.owner && !SpatialPaths.separated a.fields b.fields

def clear (origin : Origin) (live : List Origin) : Bool :=
  !live.any (origin.overlaps ·)

/-- Phases of one resolved owner in the caller and callee. A field loan
    temporarily suspends use of the parent descriptor. -/
inductive Owner (α : Type) where
  | available (payload : List α)
  | wholeLoan (payload : List α)
  | fieldLoan (payload : List α)
  | shell
  | discharged
  deriving DecidableEq

def borrowOwner (owner : Nat) (live : List Origin) : Owner α → Option (Owner α)
  | .available xs => if clear ⟨owner, []⟩ live then some (.wholeLoan xs) else none
  | _ => none

def borrowField (owner : Nat) (others : List Origin) (rows : List Row)
    (pc holder parent : Nat) : Owner α → Option (Owner α)
  | .wholeLoan xs =>
      if admits rows pc holder parent && clear ⟨owner, [0]⟩ others
      then some (.fieldLoan xs) else none
  | _ => none

inductive Outcome (α : Type) where
  | resumed (state : Owner α)
  | trapped (existingPayload : List α)
  deriving DecidableEq

/-- Reallocation failure traps before publication. The failure observation
    records the existing payload, with no continuation or owner value returned. -/
def push (growthOk : Bool) (value : α) : Owner α → Option (Outcome α)
  | .fieldLoan xs => some (if growthOk then .resumed (.wholeLoan (xs ++ [value]))
                         else .trapped xs)
  | _ => none

def endCall : Owner α → Option (Owner α)
  | .wholeLoan xs => some (.available xs)
  | _ => none

def movePayload : Owner α → Option (List α × Owner α)
  | .available xs => some (xs, .shell)
  | _ => none

def dropShell : Owner α → Option (Owner α)
  | .shell => some .discharged
  | _ => none

def normalReturn : Owner α → Bool
  | .discharged => true
  | _ => false

theorem owner_loan_blocks_discharge (xs : List α) :
    movePayload (.wholeLoan xs) = none ∧ movePayload (.fieldLoan xs) = none ∧
    dropShell (.wholeLoan xs) = none ∧ dropShell (.fieldLoan xs) = none := by
  simp [movePayload, dropShell]

theorem push_and_discharge (xs : List α) (value : α) :
    push true value (.fieldLoan xs) = some (.resumed (.wholeLoan (xs ++ [value]))) ∧
    endCall (.wholeLoan (xs ++ [value])) = some (.available (xs ++ [value])) ∧
    movePayload (.available (xs ++ [value])) = some (xs ++ [value], .shell) ∧
    dropShell (.shell : Owner α) = some .discharged ∧
    normalReturn (.discharged : Owner α) = true := by
  repeat' constructor

theorem failed_growth (xs : List α) (value : α) :
    push false value (.fieldLoan xs) = some (.trapped xs) ∧
    endCall (.fieldLoan xs) = none ∧ normalReturn (.fieldLoan xs) = false := by
  repeat' constructor

end VecFieldLoan
