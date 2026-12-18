import Init

namespace Vva

abbrev Word := BitVec 64
abbrev Slots (n : Nat) (α : Type) := Fin n → Option α

inductive Bin where
  | xor | and | or
  deriving DecidableEq, Repr

def Bin.eval : Bin → Word → Word → Word
  | .xor => (· ^^^ ·)
  | .and => (· &&& ·)
  | .or => (· ||| ·)

/-- Each index refers to a declared i64 local. Assignment is first
    initialization of a different immutable local, a subset of IR assign. -/
inductive Instr (n : Nat) where
  | lit (dst : Fin n) (word : Word)
  | copy (dst src : Fin n)
  | transfer (dst src : Fin n)
  | assign (src dst : Fin n)
  | binary (dst : Fin n) (op : Bin) (left right : Fin n)
  | drop (src : Fin n)
  deriving Repr

structure Body (n : Nat) where
  code : List (Instr n)
  result : Fin n

def setSlot (s : Slots n α) (i : Fin n) (value : Option α) : Slots n α :=
  fun j => if j = i then value else s j

def put (s : Slots n α) (i : Fin n) (v : α) : Option (Slots n α) :=
  match s i with
  | none => some (setSlot s i (some v))
  | some _ => none

/-- Dynamic transition. A failed read, repeated consumption or conflicting
    destination makes the step undefined. Binary operands are consumed in order. -/
def step (literal : Word → α) (binary : Bin → α → α → α)
    (s : Slots n α) : Instr n → Option (Slots n α)
  | .lit d w => put s d (literal w)
  | .copy d a => do put s d (← s a)
  | .transfer d a => do put (setSlot s a none) d (← s a)
  | .assign a d => do
    if a = d then none else put (setSlot s a none) d (← s a)
  | .binary d op a b => do
    let x ← s a
    let t := setSlot s a none
    let y ← t b
    put (setSlot t b none) d (binary op x y)
  | .drop a => do
    let _ ← s a
    return setSlot s a none

def cleanReturn (s : Slots n α) (result : Fin n) : Bool :=
  (List.finRange n).all (fun i => i == result || (s i).isNone)

def execute (literal : Word → α) (binary : Bin → α → α → α)
    (result : Fin n) (s : Slots n α) : List (Instr n) → Option α
  | [] => if cleanReturn s result then s result else none
  | i :: is => do execute literal binary result (← step literal binary s i) is

def denote (p : Body n) : Option Word :=
  execute id Bin.eval p.result (fun _ => none) p.code

/-- Erasing every payload to unit yields an executable, value-independent
    admission check. It still tracks the exact set of initialized slots. -/
def admit (p : Body n) : Bool :=
  (execute (fun _ => ()) (fun _ _ _ => ()) p.result (fun _ => none) p.code).isSome

def erase {α : Type} (s : Slots n α) : Slots n Unit :=
  fun i => (s i).map fun _ => ()

private theorem erase_set (s : Slots n α) (i : Fin n) (v : Option α) :
    erase (setSlot s i v) = setSlot (erase s) i (v.map fun _ => ()) := by
  funext j
  by_cases h : j = i <;> simp [erase, setSlot, h]

private theorem erase_put (s : Slots n α) (i : Fin n) (a : α) :
    (put s i a).map erase = put (erase s) i () := by
  cases h : s i <;> simp [put, erase, h, erase_set]

private theorem erase_step (s : Slots n Word) (i : Instr n) :
    (step id Bin.eval s i).map erase =
      step (fun _ => ()) (fun _ _ _ => ()) (erase s) i := by
  cases i with
  | lit d w => exact erase_put s d w
  | copy d a =>
    cases h : s a <;> simp [step, erase, h, erase_put]
  | transfer d a =>
    cases h : s a <;> simp [step, erase, h, erase_put, erase_set]
  | assign a d =>
    by_cases eq : a = d
    · simp [step, eq]
    · cases h : s a <;> simp [step, eq, erase, h, erase_put, erase_set]
  | binary d op a b =>
    by_cases eq : b = a
    · subst b
      cases h : s a <;> simp [step, setSlot, erase, h]
    · cases ha : s a <;> cases hb : s b <;>
        simp [step, erase, ha, hb, erase_put, erase_set, setSlot, eq]
  | drop a => cases h : s a <;> simp [step, erase, h, erase_set]

private theorem erase_execute (r : Fin n) (s : Slots n Word) (code : List (Instr n)) :
    (execute id Bin.eval r s code).map (fun _ => ()) =
      execute (fun _ => ()) (fun _ _ _ => ()) r (erase s) code := by
  induction code generalizing s with
  | nil =>
    have hc : cleanReturn (erase s) r = cleanReturn s r := by
      unfold cleanReturn
      congr 1
      funext i
      cases h : s i <;> simp [erase, h]
    simp only [execute, hc]
    split <;> rfl
  | cons i is ih =>
    simp only [execute, ← erase_step]
    cases h : step id Bin.eval s i with
    | none => rfl
    | some t => exact ih t

/-- For any admitted closed body, every sequential operation succeeds and the
    return reads an initialized 64-bit value. No fuel or program-size bound. -/
theorem initialization_safety (p : Body n) (h : admit p = true) :
    ∃ w : Word, denote p = some w := by
  have eq := erase_execute p.result (fun _ => none) p.code
  change ((execute _ _ p.result (erase (fun _ => none : Slots n Word)) p.code).isSome = true) at h
  rw [← eq] at h
  cases hv : denote p with
  | some w => exact ⟨w, rfl⟩
  | none =>
    unfold denote at hv
    simp [hv] at h

end Vva
