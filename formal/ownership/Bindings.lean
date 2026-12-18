import OwnershipIR

set_option maxRecDepth 16384
set_option maxHeartbeats 2400000

open OwnershipBinding

private def atSite (rows : List String) (fn : Nat) (name : String) (site : Nat) :=
  body rows fn name >>= (pc · site)

theorem emitted_disjoint_sites :
    (body Disjoint.rows 1 "direct" >>= (arrayOwner · 3)) = some (6, 3) ∧
    atSite Disjoint.rows 3 "main" 0 = some ["int", "0", "0"] ∧
    atSite Disjoint.rows 3 "main" 1 = some ["int", "1", "2"] ∧
    atSite Disjoint.rows 3 "main" 2 = some ["call", "2", "1", "0", "1"] ∧
    atSite Disjoint.rows 1 "direct" 5 = some ["read", "7", "copy", "0"] ∧
    atSite Disjoint.rows 1 "direct" 6 = some ["read", "8", "copy", "1"] ∧
    (SplitPartitions.select 3 0 2).isSome = true ∧
    atSite Disjoint.rows 1 "direct" 7 = some ["slice-borrow", "9", "mut", "6"] ∧
    atSite Disjoint.rows 1 "direct" 8 = some ["intrinsic", "10", "\"disjoint_mut\"", "9", "7", "8"] ∧
    atSite Disjoint.rows 1 "direct" 9 = some ["read", "11", "move", "10", "field", "0"] ∧
    atSite Disjoint.rows 1 "direct" 11 = some ["read", "13", "move", "10", "field", "1"] := by decide

theorem intrinsic_guard_agrees :
    let outcome rows := ((body rows 0 "probe" >>= (rawSplit · 6)).map Option.isSome)
    outcome RawSplit.rows = some true ∧ outcome Equal.rows = some false ∧
      outcome LeftOob.rows = some false ∧ outcome RightOob.rows = some false := by decide

theorem emitted_call_sites :
    (body Disjoint.rows 0 "split" >>= contract) = some ⟨⟨0, []⟩, [1], [0]⟩ ∧
    atSite Disjoint.rows 0 "split" 3 = some ["intrinsic", "6", "\"disjoint_mut\"", "5", "3", "4"] ∧
    atSite Disjoint.rows 0 "split" 7 = some ["return", "6"] ∧
    atSite Disjoint.rows 2 "transported" 6 = some ["borrow", "8", "mut", "7"] ∧
    atSite Disjoint.rows 2 "transported" 7 = some ["slice-borrow", "9", "mut", "8", "deref"] ∧
    atSite Disjoint.rows 2 "transported" 11 = some ["call", "12", "0", "9", "10", "11"] ∧
    atSite Disjoint.rows 2 "transported" 12 = some ["read", "13", "move", "12", "field", "0"] ∧
    atSite Disjoint.rows 2 "transported" 14 = some ["read", "15", "move", "12", "field", "1"] := by decide

theorem transport_contract_agrees :
    (body RawPair.rows 0 "split" >>= contract) = some ⟨⟨0, []⟩, [0], [1]⟩ ∧
    atSite RawPair.rows 0 "split" 0 = some ["intrinsic", "3", "disjoint_mut", "0", "1", "2"] ∧
    atSite RawPair.rows 0 "split" 1 = some ["return", "3"] ∧
    atSite RawPair.rows 1 "probe" 6 = some ["call", "6", "0", "5", "3", "4"] ∧
    (body WrongOwner.rows 0 "split" >>= contract).isNone = true ∧
    (body RepeatedLeaf.rows 0 "split" >>= contract).isNone = true := by decide

theorem emitted_slot_sites :
    let input := body Slots.rows 2 "partial"
    (input >>= (movedSlot · 6 8)) = some (7, 3, 0) ∧
      (input >>= (movedSlot · 6 10)) = some (7, 3, 2) ∧
      (input >>= (pc · 19)) = some ["drop-if", "7", "field", "2"] ∧
      (input >>= (pc · 20)) = some ["drop-if", "7", "field", "1"] ∧
      (input >>= (pc · 21)) = some ["drop-if", "7", "field", "0"] ∧
      (input >>= (pc · 22)) = some ["drop-if", "7"] ∧
      (input >>= (pc · 23)) = some ["return", "18"] := by decide

private def firstMove (rows : List String) (site : Nat) : Option AffineSlots.State := do
  let b ← body rows 0 "probe"
  let (_, len, index) ← movedSlot b 4 site
  guard (AffineSlots.readable len AffineSlots.full (.slot index) [])
  return AffineSlots.setMoved AffineSlots.full index true

theorem raw_slot_model_decisions :
    let decideNext rows site (rule : AffineSlots.State → Bool) :=
      (firstMove rows site).map rule
    decideNext RawSlots.rows 5 (fun s => AffineSlots.readable 2 s (.slot 1) [] &&
      AffineSlots.rootDropAllowed s [] false) = some true ∧
    decideNext Refill.rows 5 (fun s => AffineSlots.refillable 2 s (.slot 0) []) = some true ∧
    decideNext Conditional.rows 5 (fun s => AffineSlots.dropSlotAllowed 2 s 0 [] true) = some true ∧
    decideNext Duplicate.rows 5 (fun s => AffineSlots.readable 2 s (.slot 0) []) = some false ∧
    decideNext DynamicWrite.rows 5 (fun s => AffineSlots.readable 2 s .dynamic []) = some false ∧
    (firstMove SlotOob.rows 5).isNone = true := by decide

theorem raw_slot_transfers :
    (body RawSlots.rows 0 "probe" >>= (movedSlot · 4 5)) = some (4, 2, 0) ∧
    atSite RawSlots.rows 0 "probe" 7 = some ["read", "7", "copy", "4", "field", "1", "deref"] ∧
    atSite RawSlots.rows 0 "probe" 10 = some ["drop", "4"] ∧
    atSite Refill.rows 0 "probe" 9 = some ["assign", "10", "4", "field", "0"] ∧
    atSite Conditional.rows 0 "probe" 6 = some ["drop-if", "4", "field", "0"] := by decide

theorem slot_refusals_bound :
    let duplicate := body Duplicate.rows 0 "probe"
    (duplicate >>= (movedSlot · 4 5)) = some (4, 2, 0) ∧
    (duplicate >>= (movedSlot · 4 7)) = some (4, 2, 0) ∧
    (body SlotOob.rows 0 "probe" >>= (movedSlot · 4 5)) = some (4, 2, 2) ∧
    atSite Loan.rows 0 "probe" 5 = some ["borrow", "14", "shared", "4", "field", "0"] ∧
    atSite Loan.rows 0 "probe" 6 = some ["read", "5", "move", "4", "field", "0"] ∧
    atSite DynamicWrite.rows 0 "probe" 8 = some ["assign", "6", "4", "index", "13", "deref"] := by decide

theorem zero_shell_sites :
    (body ZeroDrop.rows 0 "probe" >>= (arrayOwner · 0)) = some (0, 0) ∧
    atSite ZeroDrop.rows 0 "probe" 1 = some ["drop", "0"] ∧
    (body ZeroLeak.rows 0 "probe" >>= (arrayOwner · 0)) = some (0, 0) ∧
    atSite ZeroLeak.rows 0 "probe" 2 = some ["return", "1"] := by decide

#print axioms emitted_disjoint_sites
#print axioms intrinsic_guard_agrees
#print axioms emitted_call_sites
#print axioms transport_contract_agrees
#print axioms emitted_slot_sites
#print axioms raw_slot_model_decisions
#print axioms raw_slot_transfers
#print axioms slot_refusals_bound
#print axioms zero_shell_sites
