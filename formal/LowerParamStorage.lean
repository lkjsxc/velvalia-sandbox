import IRStep

/-! Symbolic scalar storage, independent of instruction decoding and IR lowering.
Frame distances name distinct bounded slots only after a separate decoder/frame
contract checks them. Input atoms quantify over arbitrary incoming cell values. -/
namespace Vva.LowerParamStorage
open IRStep

inductive Loc where
  | reg (r : Fin 16)
  | frame (distance : Nat)
  deriving DecidableEq, Repr

inductive Atom where
  | input (loc : Loc)
  | literal (w : Word)
  deriving DecidableEq, Repr

abbrev Cells := Loc → Word
abbrev Symbols := Loc → Atom

def evalAtom (inputCells : Cells) : Atom → Word
  | .input loc => inputCells loc
  | .literal w => w

def evalSymbols (inputCells : Cells) (symbols : Symbols) : Cells :=
  fun loc => evalAtom inputCells (symbols loc)

inductive Action where
  | imm (dst : Loc) (w : Word)
  | mov (dst src : Loc)
  deriving DecidableEq, Repr

def write (cells : Loc → α) (dst : Loc) (value : α) : Loc → α :=
  fun loc => if loc = dst then value else cells loc

def apply (cells : Cells) : Action → Cells
  | .imm dst w => write cells dst w
  | .mov dst src => write cells dst (cells src)

def track (symbols : Symbols) : Action → Symbols
  | .imm dst w => write symbols dst (.literal w)
  | .mov dst src => write symbols dst (symbols src)

def applyList (cells : Cells) (actions : List Action) : Cells :=
  actions.foldl apply cells

def trackList (symbols : Symbols) (actions : List Action) : Symbols :=
  actions.foldl track symbols

def identitySymbols : Symbols := Atom.input

theorem track_sound (inputs : Cells) (symbols : Symbols) (action : Action) :
    evalSymbols inputs (track symbols action) =
      apply (evalSymbols inputs symbols) action := by
  funext loc
  cases action <;> simp only [track,apply,evalSymbols,write] <;>
    split <;> simp_all [evalAtom]

theorem trackList_sound (inputs : Cells) (symbols : Symbols) (actions : List Action) :
    evalSymbols inputs (trackList symbols actions) =
      applyList (evalSymbols inputs symbols) actions := by
  induction actions generalizing symbols with
  | nil => rfl
  | cons action rest ih =>
    change evalSymbols inputs (trackList (track symbols action) rest) =
      applyList (apply (evalSymbols inputs symbols) action) rest
    rw [ih,track_sound]

theorem identity_eval (inputs : Cells) :
    evalSymbols inputs identitySymbols = inputs := rfl

theorem execution_sound (inputs : Cells) (actions : List Action) :
    applyList inputs actions = evalSymbols inputs (trackList identitySymbols actions) :=
  (trackList_sound inputs identitySymbols actions).symm

/-- A finite equality check can establish all selected live-storage obligations.
The caller chooses the live set; this module does not compute IR liveness. -/
def agreesAt (left right : Symbols) (live : List Loc) : Bool :=
  live.all fun loc => left loc == right loc

theorem agreesAt_sound {left right : Symbols} {live : List Loc}
    (checked : agreesAt left right live = true) (inputs : Cells) :
    ∀ loc ∈ live, evalSymbols inputs left loc = evalSymbols inputs right loc := by
  intro loc member
  have same : left loc = right loc := by
    exact beq_iff_eq.mp (List.all_eq_true.mp checked loc member)
  simp only [evalSymbols,same]

theorem live_correspondence {symbols expected : Symbols} {actions : List Action}
    {live : List Loc}
    (checked : agreesAt (trackList symbols actions) expected live = true)
    (inputs : Cells) :
    ∀ loc ∈ live,
      applyList (evalSymbols inputs symbols) actions loc = evalSymbols inputs expected loc := by
  intro loc member
  rw [← trackList_sound]
  exact agreesAt_sound checked inputs loc member

theorem all_cell_correspondence {symbols expected : Symbols} {actions : List Action}
    (checked : trackList symbols actions = expected) (inputs : Cells) :
    applyList (evalSymbols inputs symbols) actions = evalSymbols inputs expected := by
  rw [← trackList_sound,checked]

def destination : Action → Loc
  | .imm dst _ | .mov dst _ => dst

def written (actions : List Action) : List Loc := actions.map destination

theorem apply_unchanged {action : Action} {loc : Loc}
    (outside : loc ≠ destination action) (cells : Cells) :
    apply cells action loc = cells loc := by
  cases action <;> simp_all [apply,write,destination]

theorem applyList_unchanged {actions : List Action} {loc : Loc}
    (outside : loc ∉ written actions) (cells : Cells) :
    applyList cells actions loc = cells loc := by
  induction actions generalizing cells with
  | nil => rfl
  | cons action rest ih =>
    have separate : loc ≠ destination action := by
      intro same
      exact outside (by simp [written,same])
    have tail : loc ∉ written rest := by
      intro member
      exact outside (by simp [written] at member ⊢; exact Or.inr member)
    change applyList (apply cells action) rest loc = cells loc
    rw [ih tail,apply_unchanged separate]

/-- Equality on the union of both write sets is an executable all-cell check.
Every cell outside the union is unchanged on both sides. -/
def equivalent (left right : List Action) : Bool :=
  agreesAt (trackList identitySymbols left) (trackList identitySymbols right)
    (written left ++ written right)

theorem equivalent_sound {left right : List Action}
    (checked : equivalent left right = true) (inputs : Cells) :
    applyList inputs left = applyList inputs right := by
  funext loc
  by_cases member : loc ∈ written left ++ written right
  · rw [execution_sound,execution_sound]
    exact agreesAt_sound checked inputs loc member
  · have leftOut : loc ∉ written left := by
      intro h
      exact member (List.mem_append.mpr (Or.inl h))
    have rightOut : loc ∉ written right := by
      intro h
      exact member (List.mem_append.mpr (Or.inr h))
    rw [applyList_unchanged leftOut,applyList_unchanged rightOut]

def savedRegisters : List Loc := [.reg 3,.reg 14,.reg 15]
def protectedRegisters : List Loc := [.reg 4,.reg 5,.reg 12,.reg 13]

def restores (actions : List Action) (locations : List Loc) : Bool :=
  agreesAt (trackList identitySymbols actions) identitySymbols locations

def restoresSaved (actions : List Action) : Bool := restores actions savedRegisters
def restoresProtected (actions : List Action) : Bool := restores actions protectedRegisters

theorem restores_sound {actions : List Action} {locations : List Loc}
    (checked : restores actions locations = true) (inputs : Cells) :
    ∀ loc ∈ locations, applyList inputs actions loc = inputs loc := by
  intro loc member
  rw [execution_sound]
  exact agreesAt_sound checked inputs loc member

theorem saved_restored {actions : List Action}
    (checked : restoresSaved actions = true) (inputs : Cells) :
    ∀ loc ∈ savedRegisters, applyList inputs actions loc = inputs loc :=
  restores_sound checked inputs

theorem protected_restored {actions : List Action}
    (checked : restoresProtected actions = true) (inputs : Cells) :
    ∀ loc ∈ protectedRegisters, applyList inputs actions loc = inputs loc :=
  restores_sound checked inputs

#print axioms track_sound
#print axioms trackList_sound
#print axioms identity_eval
#print axioms execution_sound
#print axioms agreesAt_sound
#print axioms live_correspondence
#print axioms all_cell_correspondence
#print axioms apply_unchanged
#print axioms applyList_unchanged
#print axioms equivalent_sound
#print axioms restores_sound
#print axioms saved_restored
#print axioms protected_restored
end Vva.LowerParamStorage
