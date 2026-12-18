import UnitSealFiles

open UnitSeal UnitSealRows OpaqueAdmission
namespace OpaqueControls

set_option maxRecDepth 32768
set_option maxHeartbeats 0

deriving instance DecidableEq for Scope
deriving instance DecidableEq for CheckedBody
deriving instance DecidableEq for OpaqueAdmission.Input

private abbrev Facts := UnitSealRows.Key

private def decoded (owner client : String) : Option (OpaqueAdmission.Input Facts) := do
  reuseInput "vault" "client" (← UnitSealCases.files.lookup owner) (← UnitSealCases.files.lookup client)

private def before := decoded "vault" "nested_whole"
private def half := decoded "vault_half" "client_half"
private def wide := decoded "vault_pair" "client_pair"
private def oldLoan := decoded "vault_open" "client_open"
private def sealedLoan := decoded "vault" "nested_borrow"

/-- Pin the concrete member counts, so an omitted edit cannot pass on the
strength of equality between missing or accidentally identical public views. -/
private def members (i : Option (OpaqueAdmission.Input Facts)) : Option (List Nat) := do
  let d ← (← i).scope.types[7]?
  let .record fields := d.shape | none
  return fields

theorem concrete_layout_controls : members before = some [3] ∧ members half = some [3] ∧
    members wide = some [3,3] ∧ UnitSealFile_vault.rows ≠ UnitSealFile_vault_half.rows := by
  decide +kernel

theorem public_inputs_bound :
    before.isSome ∧ before.map publicInput = half.map publicInput ∧
    half.map publicInput = wide.map publicInput := by decide +kernel

/-- Apply the universal transfer theorem to the three decoded raw pairs. An
arbitrary ordinary checker still gets the same raw function rows, import
contracts, nominal origins, Copy flag and nonopaque declarations in each case. -/
theorem decoded_transfer (ordinary : OpaqueAdmission.Input Facts → Bool) :
    before.map (admission ordinary) = half.map (admission ordinary) ∧
    half.map (admission ordinary) = wide.map (admission ordinary) := by
  have transport (a b : Option (OpaqueAdmission.Input Facts))
      (h : a.map publicInput = b.map publicInput) :
      a.map (admission ordinary) = b.map (admission ordinary) := by
    cases a with
    | none => cases b <;> simp_all
    | some a =>
      cases b with
      | none => simp at h
      | some b =>
        exact congrArg some (admission_invariant ordinary (Option.some.inj h))
  exact ⟨transport _ _ public_inputs_bound.2.1,transport _ _ public_inputs_bound.2.2⟩

private def sealDecision (a : OpaqueAdmission.Input Facts) : Bool := admitUnit ⟨a.scope,a.bodies⟩

theorem sealed_field_borrow_invalidates :
    oldLoan.map sealDecision = some true ∧ sealedLoan.map sealDecision = some false ∧
    oldLoan.map publicInput ≠ sealedLoan.map publicInput ∧ before.map sealDecision = some true := by
  decide +kernel

/-- Every represented use in the chosen two-word consumer is covered, even if
the client never executes that particular body or instruction. -/
theorem decoded_wide_forbids_access {a : OpaqueAdmission.Input Facts} (decodedWide : wide = some a)
    (bodyIn : f ∈ a.bodies) (rowIn : r ∈ f.rows) (owner : a.scope.owner use.ty = some decl)
    (foreign : a.scope.principal ≠ decl.principal) : ¬ Accesses a.scope r.op use := by
  have admitted : before.map (admission fun _ => true) = some true := by decide +kernel
  have publicEq := public_inputs_bound.2.1.trans public_inputs_bound.2.2
  rw [decodedWide] at publicEq
  generalize h : before = old at publicEq admitted
  cases old with
  | none => contradiction
  | some i =>
    exact reused_forbids_access (fun _ => true) (Option.some.inj publicEq)
      (Option.some.inj admitted) bodyIn rowIn owner foreign

private def remapped := decoded "vault_remapped" "client_remapped"

private def rebound (a : OpaqueAdmission.Input Facts) : Rebound Facts :=
  ⟨⟨a.scope,a.bodies⟩,a.facts⟩

private def borrowedRoot (a : Option (OpaqueAdmission.Input Facts)) : Option Nat := do
  let f ← (← a).bodies.head?
  let r ← f.rows.find? (fun row => row.atSite.token == "@32")
  let .place .borrow ⟨t,[.field 0]⟩ := r.op | none
  return t

/-- The private type was inserted after the original sealed declaration. The
actual site now borrows through envelope slot 10 instead of 9. Both files pass
the fresh concrete seal checker; their compact signatures and typed body agree. -/
theorem remapped_public_input :
    before.map (·.facts) = remapped.map (·.facts) ∧
    members remapped = some [3,8] ∧
    borrowedRoot before = some 9 ∧ borrowedRoot remapped = some 10 ∧
    remapped.map sealDecision = some true := by decide +kernel

theorem decoded_remap_transfer (ordinary : Facts → Bool)
    {b a : OpaqueAdmission.Input Facts} (old : before = some b) (fresh : remapped = some a)
    (previous : reboundAdmission ordinary (rebound b) = true)
    (bodyIn : f ∈ a.bodies) (rowIn : r ∈ f.rows) (owner : a.scope.owner use.ty = some decl)
    (foreign : a.scope.principal ≠ decl.principal) :
    reboundAdmission ordinary (rebound a) = true ∧ ¬ Accesses a.scope r.op use := by
  have eq := remapped_public_input.1
  rw [old,fresh] at eq
  have ok := remapped_public_input.2.2.2.2
  rw [fresh] at ok
  exact rebound_forbids_access ordinary previous (Option.some.inj eq)
    (Option.some.inj ok) bodyIn rowIn owner foreign

private def viewKey (provider client : String) : Option Key := do
  let a ← UnitSealCases.files.lookup provider
  let b ← UnitSealCases.files.lookup client
  return (← reuseInput "views" "client" a b).facts

private def holderSlots (k : Option Key) : Option (List Nat) := do
  let (authority,row) ← (← k).1[9]?
  guard (authority == .imported ⟨"views",9⟩)
  return row.types

/-- Field 0 holds the loan in the old and trailing-word implementations. Moving
that reference to field 1 changes its canonical holder path and the receipt. -/
theorem sparse_view_witness :
    let a := viewKey "views" "whole_view_relay"
    let b := viewKey "views_trailing" "whole_view_trailing"
    let c := viewKey "views_shifted" "whole_view_shifted"
    a = b ∧ b ≠ c ∧ holderSlots a = some [8] ∧ holderSlots c = some [0,8] := by
  decide +kernel

#print axioms sparse_view_witness
#print axioms remapped_public_input
#print axioms decoded_remap_transfer
#print axioms decoded_wide_forbids_access
#print axioms concrete_layout_controls
#print axioms public_inputs_bound
#print axioms decoded_transfer
#print axioms sealed_field_borrow_invalidates

end OpaqueControls
