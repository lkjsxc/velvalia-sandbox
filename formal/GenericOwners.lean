import UnitSeal

/-! First-order operation provenance, not a generic instantiation calculus.
An authenticated import chooses the operation. The local adapter keeps its own
scope even if its symbol or source map spells the owner's name. -/
namespace GenericOwners
open UnitSeal

structure Origin where
  principal : String
  operation : String
  deriving DecidableEq, Repr

/-- The unit binder supplies this table. None means a local definition; Some
retains the original provider origin, not the immediate reexporting unit. -/
structure BindingTable where
  principal : String
  names : List String
  imports : List (Option Origin)
  deriving Repr

def resolve (t : BindingTable) (slot : Nat) : Option Origin := do
  let name ← t.names[slot]?
  match ← t.imports[slot]? with
  | some original => some original
  | none => some ⟨t.principal,name⟩

theorem imported_origin (named : t.names[slot]? = some name)
    (bound : t.imports[slot]? = some (some original)) :
    resolve t slot = some original := by
  simp [resolve,named,bound]

theorem local_origin (named : t.names[slot]? = some name)
    (localBound : t.imports[slot]? = some none) :
    resolve t slot = some ⟨t.principal,name⟩ := by
  simp [resolve,named,localBound]

/-- No name normalization, source-file label or claimed principal is consulted.
The signature map has already selected an authentic imported operation. -/
def claimedResolve (t : BindingTable) (slot : Nat) (_claim : Origin) : Option Origin :=
  resolve t slot

theorem claim_irrelevant :
    claimedResolve t slot first = claimedResolve t slot second := rfl

def reexport (t : BindingTable) (slots : List Nat) : Option (List Origin) :=
  slots.mapM (resolve t)

theorem singleton_reexport (bound : resolve t slot = some original) :
    reexport t [slot] = some [original] := by
  simp [reexport,bound]

/-- A selected call changes the executing frame, never the caller's static scope. -/
structure Frame where
  executing : String
  callers : List String
  deriving DecidableEq, Repr

def enter (t : BindingTable) (slot : Nat) (frame : Frame) : Option Frame := do
  let selected ← resolve t slot
  return ⟨selected.principal,frame.executing :: frame.callers⟩

def leave (frame : Frame) : Option Frame := do
  let caller :: rest := frame.callers | none
  return ⟨caller,rest⟩

theorem enter_original (bound : resolve t slot = some original) :
    enter t slot frame = some ⟨original.principal,frame.executing :: frame.callers⟩ := by
  simp [enter,bound]

theorem return_restores_caller (bound : resolve t slot = some original) :
    (enter t slot frame).bind leave = some frame := by
  cases frame
  simp [enter,leave,bound]

/-- Calls cannot lend their callee's representation privilege to surrounding
adapter rows. This holds for every row and nested field path in an admitted
linked image, independently of the adapter's spelling or call chain. -/
theorem adapter_no_privilege (link : Linked units) (unitIn : adapter ∈ units)
    (bodyIn : body ∈ adapter.definitions) (rowIn : row ∈ body.rows)
    (sealedAt : adapter.scope.owner use.ty = some original)
    (foreign : adapter.scope.principal ≠ original.principal) :
    ¬ Accesses adapter.scope row.op use :=
  linked_forbids_foreign link unitIn bodyIn rowIn sealedAt foreign

/-- Today's ordinary import compares a whole declared type. A replaceable slot
would require an additional substitution judgment; its name is insufficient. -/
def exactTypeImport (authenticated supplied : List String) : Bool :=
  authenticated == supplied

theorem changed_type_refused (different : authenticated ≠ supplied) :
    exactTypeImport authenticated supplied = false := by
  simp [exactTypeImport,different]

#print axioms imported_origin
#print axioms local_origin
#print axioms claim_irrelevant
#print axioms singleton_reexport
#print axioms enter_original
#print axioms return_restores_caller
#print axioms adapter_no_privilege
#print axioms changed_type_refused
end GenericOwners
