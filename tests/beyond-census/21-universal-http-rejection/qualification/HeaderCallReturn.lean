import HeaderFrameSites
import MappingLayout

namespace HeaderCallReturn
open Vva.HttpRejection Vva.HttpRejection.ResultCopy
open PhysicalRelease CallerReturn ParserBoundary ParserCleanup RawPrefix
open PoolLayout PoolInstall HeapTrace Physical CutHistory ByteRegion

/-- Each decoded result-copy source uniquely identifies its current PC. -/
theorem uniqueCopyOffsets : (HeaderFrameSites.copies.map Prod.snd).Nodup := by decide

def linkedCopySite (why : Cause) : Nat :=
  ((HeaderFrameSites.copies.find? fun pair => pair.2 == sourceOffset why).getD (0, 0)).1

theorem linkedCopySite_mem (why : Cause) :
    (linkedCopySite why, sourceOffset why) ∈ HeaderFrameSites.copies := by
  cases why with
  | prior k => cases k <;> decide
  | duplicate k | conversionError k => cases k <;> decide
  | _ => decide

/-- The allocator's existing geometry covers table updates, pooled or
    dedicated block edits, and new grants against the complete live frame. -/
theorem heapEdit {sites : List HeaderFrame.Store} (e : HeaderFrame.Edit) (geometry : Geometry h ⟨origin,9944⟩)
    (loc : (⟨e.area.start,e.area.size⟩ : Span).within buffer)
    (binding : buffer = tableArea ∨ (∃ p k, Arena.reserved h p k ∧ buffer = occupied p k) ∨
      MappingLayout.Free h ⟨origin,9944⟩ buffer) : HeaderFrame.Covered sites origin e := by
  have apart : buffer.separate ⟨origin,9944⟩ := by
    rcases binding with rfl | ⟨p,k,hr,rfl⟩ | free
    · exact geometry.table
    · exact geometry.stack p k hr
    · exact free.stackApart
  apply HeaderFrame.Covered.external
  simpa [HeaderFrame.apart, HeaderFrame.Area.stop, Span.separate, Span.stop] using subframe loc apart

/-- Each rejection cause selects one of the concrete protected headers.
    Both bytes of its status survive the calls on the way to the copy. -/
theorem headerAcrossCalls (why : Cause) (ops : List HeaderFrame.Edit)
    (range : ∀ e ∈ ops, HeaderFrame.Covered HeaderFrameSites.calls origin e)
    (before : resultHeader m (origin + (9928 - sourceOffset why)) status) :
    resultHeader (ops.foldl HeaderFrame.apply m) (origin + (9928 - sourceOffset why)) status := by
  let cell : HeaderFrame.Area := ⟨9928 - sourceOffset why, 10⟩
  have found : cell ∈ HeaderFrameSites.headers := by
    cases why with
    | prior k => cases k <;> decide
    | duplicate k | conversionError k => cases k <;> decide
    | _ => decide
  have member : cell ∈ HeaderFrameSites.acrossCalls := by
    simp [HeaderFrameSites.acrossCalls, found]
  have fits := of_decide_eq_true (List.all_eq_true.mp HeaderFrameSites.fits cell member)
  have atByte := HeaderFrame.preserves HeaderFrameSites.callsOK cell member fits ops range m
  exact ⟨fun i hi => (atByte i (by dsimp [cell]; omega)).trans (before.1 i hi),
    (atByte 8 (by change 8 < 10; decide)).trans before.2.1,
    (atByte 9 (by change 9 < 10; decide)).trans before.2.2⟩

/-- The decoded edit table supplies the field-write premise of physical cleanup.
    Parser base starts one word above the nested call's return-address slot. -/
theorem kept (ops : List HeaderFrame.Edit) (initial : ResultCopy.Memory)
    (range : ∀ e ∈ ops, HeaderFrame.Covered HeaderFrameSites.body origin e) :
    preserves initial (ops.foldl HeaderFrame.apply initial) (origin+8) := by
  intro o ho p lo hi
  have mem : (⟨8+o,8⟩ : HeaderFrame.Area) ∈ HeaderFrame.saved := by
    simp [protectedOffsets] at ho
    rcases ho with rfl | rfl | rfl | rfl | rfl | rfl <;> decide
  change origin+8+o ≤ p at lo
  change p < origin+8+o+8 at hi
  have fits : 8+o+8 ≤ 9944 := by simp [protectedOffsets] at ho; omega
  have kept := HeaderFrame.preserves HeaderFrameSites.bodyOK _ mem fits ops range initial
    (p-(origin+8+o)) (by dsimp; omega)
  simpa only [show origin+(8+o)+(p-(origin+8+o))=p by omega] using kept

/-- On a physical field history with the audited edits, cleanup releases exactly
    the observed owners, and the caller receives its error with registers restored. -/
theorem returned {why : Cause} {last : State} (baseAt : base = origin+8)
    (ops : List HeaderFrame.Edit) (range : ∀ e ∈ ops, HeaderFrame.Covered HeaderFrameSites.body origin e)
    (atCut : pre = ops.foldl HeaderFrame.apply init)
    (plan : Plan (ownerView s.bank) events owners)
    (start : Trace (base+10304) s.bank s.world s.words)
    (projected : wordFrame (base+10304) s.words (ReturnedStatus.words init))
    (history : SlotHistory.Replay (base+10304) events s init last pre)
    (imageAt : Image last.world.heap pre region) (geometry : Geometry last.world.heap (window base))
    (saved : Saved init base r) (tag : resultHeader pre (base+9920-sourceOffset why) 400)
    (c : Certificate image lo hi (linkedCopySite why) (2^32-9912) (2^32-sourceOffset why))
    (room : base+9936<2^64) (width : r.dest+224<2^64)
    (dest : (frame base).stop+8 ≤ r.dest ∨ r.dest+224 ≤ base) :
    let slots := RawPrefix.slots (base+10304) owners (ptr last.bank)
    ∃ fin out, PhysicalRelease.run (slots.map Prod.fst) ⟨last.world.heap,pre⟩ = some (fin,HttpOptionRelease.calls slots) ∧
      (∀ x, x≠0 → (OwnerExit.live fin.heap x ↔ OwnerExit.live last.world.heap x ∧ x∉HttpOptionRelease.calls slots)) ∧
      Image fin.heap fin.memory region ∧ leave c fin.memory base r.pc = some (out,savedRegs r) ∧
      resultHeader out.memory r.dest 400 ∧ out.directionFlag=false ∧ out.ax=0 := by
  exact ParserCleanup.result plan start projected history imageAt geometry saved
    (baseAt ▸ atCut ▸ kept ops init range) tag c room width dest

#print axioms headerAcrossCalls
#print axioms returned

end HeaderCallReturn
