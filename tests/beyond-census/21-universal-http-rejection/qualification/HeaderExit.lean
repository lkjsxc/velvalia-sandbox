import HeaderMemory

namespace HeaderMemory
open Vva.HttpRejection Vva.HttpRejection.HeaderFrame
open FieldExecution Physical HeapTrace ByteRegion PoolLayout PoolInstall
open PhysicalRelease MappedCapacity RawPrefix

def releaseEdits (s : Mem) (x : Block) : List Edit :=
  if x.cls ≤ 16 then
    [store (x.base+8) 8 (OwnerExit.head (s.heap.free x.cls)),store (headAt x.cls) 8 x.base]
  else
    [⟨⟨x.base,(DedicatedHistory.pageMap x.base x.cls).bytes⟩,fun _ => none⟩]

def released (s : Mem) (x : Block) : Mem :=
  {s.edit (releaseEdits s x) with heap := OwnerExit.change s.heap x.base x.cls}

/-- The failed UTF-8 conversion destroys the temporary before the retained
    owners. Pooled releases write two words. Dedicated releases unmap pages. -/
theorem releaseTemp (g : Good c bs s) (t : Temp c bs s v) (blk : v.block = some x)
    (tab : Apart c tableArea) :
    let u := released s x
    PhysicalRelease.release ⟨s.heap,s.bytes⟩ v.pointer = some ⟨u.heap,u.bytes⟩ ∧
      Locations c.origin s.bytes (releaseEdits s x) ∧ Safe c (releaseEdits s x) ∧
      Good c bs u := by
  let u := released s x
  have own := t.own blk
  have hr := Arena.ownedReserved own
  have ptr : v.pointer = x.base+16 := by simp [Physical.Vector.pointer,blk]
  have nz : x.base+16 ≠ 0 := by omega
  have rel : OwnerExit.release s.heap (x.base+16) = some u.heap := by
    simp [OwnerExit.release,nz,own.1,own.2.1,own.2.2.1,own.2.2.2,u,released]
  have run : PhysicalRelease.release ⟨s.heap,s.bytes⟩ v.pointer = some ⟨u.heap,u.bytes⟩ := by
    rw [ptr]
    have cls := g.image.classes _ _ hr
    by_cases small : x.cls ≤ 16
    · have head := g.image.heads x.cls (by omega)
      simp only [PhysicalRelease.release,nz,if_false,Nat.add_sub_cancel,cls,rel,small,if_true,head]
      simp [head,u,released,Mem.edit,releaseEdits,small,HeaderSteps.freedBytes,FieldExecution.run]
      <;> rfl
    · simp [PhysicalRelease.release,nz,cls,rel,small,u,released,Mem.edit,releaseEdits,FieldExecution.run]
      <;> rfl
  obtain ⟨final,ran,_,img,geo,_⟩ := PhysicalRelease.step (s:=⟨s.heap,s.bytes⟩) g.image g.geometry
    (p:=v.pointer) (.inr ⟨_,_,ptr,own⟩)
  rw [run] at ran
  cases ran
  have ranges (e : Edit) (he : e ∈ releaseEdits s x) :
      (span e).within (occupied x.base x.cls) ∨ (span e).within tableArea := by
    unfold releaseEdits at he
    split at he
    · rename_i small
      simp only [List.mem_cons,List.not_mem_nil,or_false] at he
      rcases he with rfl|rfl
      · exact .inl (CallerStorage.transWithin (headerWord _ _ 8 (by decide)) (MappingLayout.logical _ _))
      · exact .inr (tableWord x.cls (by omega))
    · rename_i large
      simp only [List.mem_singleton] at he
      subst e
      left
      rw [occupied,if_neg large]
      exact ⟨Nat.le_refl _,Nat.le_refl _⟩
  have stores (e) (he : e ∈ releaseEdits s x) : Address c.origin s.bytes e := by
    rcases ranges e he with obj|tbl
    · exact .runtime g.image g.geometry (t.mapped x blk) obj (.inr (.inl ⟨_,_,hr,rfl⟩))
    · exact .runtime g.image g.geometry g.table tbl (.inl rfl)
  have old (j b) (mem : Blocks bs j b) : Agree s.bytes u.bytes b.extent := by
    apply stays
    intro e he
    rcases ranges e he with obj|tbl
    · exact subframe obj (t.separate g blk mem)
    · exact subframe tbl (g.image.apart _ _ (Arena.ownedReserved (bankOwn g.valid mem)))
  have valid := validFrame g.valid (disposeFrame bs s.world x (PoolLayout.payload u.bytes) own
    (fun j b mem => subframe (MappingLayout.logical _ _) (t.separate g blk mem)) (FieldCuts.payloadFrame g.valid old))
  have backed : Backed u.bytes tableArea := by
    by_cases small : x.cls ≤ 16
    · simp only [u,released,Mem.edit,releaseEdits,if_pos small]
      exact MappedCapacity.release g.table
    · have sep := g.geometry.metadata _ _ hr
      rw [occupied,if_neg small] at sep
      simp only [u,released,Mem.edit,releaseEdits,if_neg small]
      exact backedFrame g.table (offMap sep)
  refine ⟨run,by simpa using Locations.operation stores (rest:=[]) .nil,?_,img,geo,backed,valid⟩
  intro e he
  exact (ranges e he).elim (fun ob => subApart ob (t.loans x blk)) (fun tb => subApart tb tab)

/-- Source slots bind the tag and status stores regardless of code order. -/
theorem uniqueErrorOffsets : (HeaderFrameSites.errorStores.map Prod.fst).Nodup := by decide

def errorPCs (why : Cause) : Nat × Nat :=
  ((HeaderFrameSites.errorStores.find? fun row => row.1 == sourceOffset why).getD (0, 0, 0)).2

def rel (why : Cause) := 9928-sourceOffset why
def err (o : Nat) (why : Cause) : List Edit :=
  [store (o+rel why) 8 1,store (o+rel why+8) 2 400]

theorem errLoc (o : Nat) (m : BytesMem) (why : Cause) : Locations o m (err o why) := by
  have both : ((errorPCs why).1,⟨rel why,8⟩) ∈ ordinary ∧
      ((errorPCs why).2,⟨rel why+8,2⟩) ∈ ordinary := by
    simp only [ordinary,List.mem_filter]
    cases why with
    | prior k => cases k <;> decide
    | duplicate k | conversionError k => cases k <;> decide
    | _ => decide
  have bound (e) (he : e ∈ err o why) : Address o m e := by
    simp only [err,List.mem_cons,List.not_mem_nil,or_false] at he
    rcases he with rfl|rfl
    · exact .localSite _ both.1 rfl
    · exact .localSite _ both.2 (by simp [store,Area.shift,Nat.add_assoc])
  simpa using Locations.operation bound (rest:=[]) .nil

theorem offRange (why : Cause) : 2728 ≤ sourceOffset why ∧ sourceOffset why ≤ 7096 := by
  cases why with
  | prior k => cases k <;> decide
  | duplicate k | conversionError k => cases k <;> decide
  | _ => decide

theorem errLocal (c : Context) (why : Cause) : Local c (err c.origin why) := by
  have := offRange why
  intro e he
  simp only [err,List.mem_cons,List.not_mem_nil,or_false] at he
  rcases he with rfl|rfl <;> simp [span,store,Span.within,Context.stack,Span.stop,rel] <;> omega

theorem errTag (m : BytesMem) (why : Cause) :
    ResultCopy.resultHeader (FieldExecution.run m (err o why)) (o+8+9920-sourceOffset why) 400 := by
  have := offRange why
  rw [show o+8+9920-sourceOffset why = o+rel why by unfold rel; omega]
  unfold err
  generalize o+rel why = p
  refine ⟨?_,?_,?_⟩
  · intro i hi
    have pos : i=0 ∨ i=1 ∨ i=2 ∨ i=3 ∨ i=4 ∨ i=5 ∨ i=6 ∨ i=7 := by omega
    rcases pos with rfl|rfl|rfl|rfl|rfl|rfl|rfl|rfl <;>
      simp [FieldExecution.run,HeaderFrame.apply,store,Area.stop,Nat.add_assoc,Nat.add_sub_cancel_left] <;> omega
  all_goals simp [FieldExecution.run,HeaderFrame.apply,store,Area.stop,Nat.add_assoc,Nat.add_sub_cancel_left]

end HeaderMemory
