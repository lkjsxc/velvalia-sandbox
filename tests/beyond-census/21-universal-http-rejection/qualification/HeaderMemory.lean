import FieldExecution

namespace HeaderMemory
open Vva.HttpRejection Vva.HttpRejection.HeaderFrame
open FieldExecution Physical HeapTrace ByteRegion PoolLayout PoolInstall
open PhysicalRelease MappedCapacity

/-- Two immutable loans may overlap each other. Only their separation from
    writes matters. The origin is the return-address slot of a nested call. -/
structure Context where
  origin : Nat
  request : Span
  methods : Span

def Context.stack (c : Context) : Span := ⟨c.origin,9944⟩
def Apart (c : Context) (s : Span) := s.separate c.request ∧ s.separate c.methods
def Safe (c : Context) (ops : List Edit) := ∀ e ∈ ops, Apart c (span e)

theorem Safe.cat (a : Safe c xs) (b : Safe c ys) : Safe c (xs ++ ys) :=
  fun e h => (List.mem_append.mp h).elim (a e) (b e)

theorem subApart {s t : Span} (sub : s.within t) (d : Apart c t) : Apart c s :=
  ⟨subframe sub d.1,subframe sub d.2⟩

structure Mem where
  heap : OwnerExit.Heap
  epoch : Nat → Nat
  bytes : BytesMem
  region : Region

def Mem.world (s : Mem) := view s.heap s.epoch s.bytes
def Mem.edit (s : Mem) (ops : List Edit) := {s with bytes := FieldExecution.run s.bytes ops}
def Mem.state (s : Mem) (bs : Banks) (pr : Words) : CutHistory.State := ⟨bs,s.world,pr⟩

structure Good (c : Context) (bs : Banks) (s : Mem) : Prop where
  image : Image s.heap s.bytes s.region
  geometry : Geometry s.heap c.stack
  table : Backed s.bytes tableArea
  valid : Valid bs s.world

/-- The current temporary owns the entire rounded mapping for a dedicated
    allocation. In particular its unmap cannot invalidate either input. -/
structure Temp (c : Context) (bs : Banks) (s : Mem) (v : Physical.Vector) : Prop where
  valid : v.valid s.world
  mapped : ∀ b, v.block = some b → Backed s.bytes (occupied b.base b.cls)
  distinct : ∀ j a b, v.block = some a → Blocks bs j b → a.base ≠ b.base
  loans : ∀ b, v.block = some b → Apart c (occupied b.base b.cls)

theorem Temp.empty : Temp c bs s ⟨[],0,none⟩ :=
  ⟨nullValid _,by simp,by simp,by simp⟩

theorem Temp.own (t : Temp c bs s v) (blk : v.block = some b) :
    OwnerExit.owned s.heap b.base b.cls := by
  have h := t.valid.2.2.2
  rw [blk] at h
  exact h.1

theorem Temp.separate (t : Temp c bs s v) (g : Good c bs s) (blk : v.block = some b)
    (old : Blocks bs j a) : (occupied b.base b.cls).separate a.extent :=
  g.geometry.neighbors _ _ _ _ (Arena.ownedReserved (t.own blk))
    (Arena.ownedReserved (bankOwn g.valid old)) (t.distinct _ _ _ blk old)

theorem backedFrame (old : Backed m s) (kept : Agree m t s) : Backed t s := by
  intro p lo hi
  rw [kept p lo hi]
  exact old p lo hi

theorem stays (d : ∀ e ∈ ops, (span e).separate a) : Agree m (FieldExecution.run m ops) a := by
  induction ops generalizing m with
  | nil => exact fun _ _ _ => rfl
  | cons e es ih =>
    apply agreeTrans (m':=HeaderFrame.apply m e) _ (ih (fun x h => d x (List.mem_cons_of_mem _ h)))
    intro p lo hi
    have out := d e (by simp)
    change e.area.start+e.area.size ≤ a.base ∨ a.stop ≤ e.area.start at out
    simp [HeaderFrame.apply,Area.stop,show ¬ (e.area.start ≤ p ∧ p < e.area.start+e.area.size) by omega]

def Local (c : Context) (ops : List Edit) := ∀ e ∈ ops, (span e).within c.stack

theorem Local.keeps (loc : Local c ops) (apart : c.stack.separate s) :
    Agree m (FieldExecution.run m ops) s := stays (fun e h => subframe (loc e h) apart)

theorem Local.safe (loc : Local c ops) (d : Apart c c.stack) : Safe c ops :=
  fun e h => subApart (loc e h) d

theorem Good.frame (g : Good c bs s) (tab : Agree s.bytes m tableArea)
    (hdr : ∀ p k, Arena.reserved s.heap p k → ∀ off, off ≤ 8 → Agree s.bytes m (wordAt (p+off)))
    (banks : ∀ j b, Blocks bs j b → Agree s.bytes m b.extent) :
    Good c bs {s with bytes := m} :=
  ⟨PoolContinuation.metadataFrame g.image tab hdr,g.geometry,backedFrame g.table tab,
    validFrame g.valid ⟨fun _ _ _ h => h,fun _ _ _ => rfl,FieldCuts.payloadFrame g.valid banks⟩⟩

theorem Good.localEdit (g : Good c bs s) (loc : Local c ops) : Good c bs (s.edit ops) := by
  have frame (p k) (hr : Arena.reserved s.heap p k) : Agree s.bytes (s.edit ops).bytes (Arena.Extent p k) :=
    subAgree (MappingLayout.logical p k) (loc.keeps (g.geometry.stack p k hr).symm)
  exact g.frame (loc.keeps g.geometry.table.symm)
    (fun p k hr off hi => subAgree (headerWord p k off hi) (frame p k hr))
    (fun _ _ hb => frame _ _ (Arena.ownedReserved (bankOwn g.valid hb)))

theorem Temp.localEdit (t : Temp c bs s v) (g : Good c bs s) (loc : Local c ops) :
    Temp c bs (s.edit ops) v := by
  have kept (b) (blk : v.block = some b) : Agree s.bytes (s.edit ops).bytes (occupied b.base b.cls) :=
    loc.keeps (g.geometry.stack _ _ (Arena.ownedReserved (t.own blk))).symm
  refine ⟨⟨t.valid.1,t.valid.2.1,?_,t.valid.2.2.2⟩,
    fun b hb => backedFrame (t.mapped b hb) (kept b hb),t.distinct,t.loans⟩
  apply ofReadable
  apply keepReadable (StatusCaller.readable v t.valid (fun b hb =>
    MappedCapacity.sub (t.mapped b hb) (MappingLayout.logical _ _)))
  cases blk : v.block with
  | none =>
    have cap := t.valid.2.2.2
    rw [blk] at cap
    have len := t.valid.2.1
    intro q lo hi
    change v.pointer ≤ q at lo
    change q < v.pointer+v.bytes.length at hi
    omega
  | some b =>
    exact subAgree (Footprint.payloadWithin t.valid blk)
      (subAgree (MappingLayout.logical _ _) (kept b blk))

theorem appendLocations (a : Locations o m xs) (b : Locations o (FieldExecution.run m xs) ys) :
    Locations o m (xs ++ ys) := by
  induction a with
  | nil => exact b
  | operation head _ ih =>
    rw [List.append_assoc]
    exact .operation head (ih (by simpa only [FieldExecution.run,List.foldl_append] using b))

/-- A successful sealed resize. Credit is needed only on the full branch.
    The reservation is over the allocator state, independent of the caller's
    stack contents, status, slot history, and parser control flow. -/
structure Runtime (c : Context) where
  reserve : OwnerExit.Heap → Region → Nat → Prop
  weaken : ∀ {h r n k}, reserve h r n → k ≤ n → reserve h r k
  resize : Mem → Physical.Vector → List Edit → OwnerExit.Heap → (Nat → Nat) → Region → Block → Prop
  grow : ∀ {bs s v n}, Good c bs s → Temp c bs s v →
    v.bytes.length = v.capacity → reserve s.heap s.region (n+1) →
    ∃ ops h ep r b,
      let next := Mem.mk h ep (FieldExecution.run s.bytes ops) r
      resize s v ops h ep r b ∧ Locations c.origin s.bytes ops ∧ Safe c ops ∧
      Good c bs next ∧ Temp c bs next ⟨v.bytes,ByteResize.grow v.capacity,some b⟩ ∧
      reserve h r n

def pushByte (v : Physical.Vector) (b : UInt8) : Edit :=
  ⟨⟨v.pointer+v.bytes.length,1⟩,fun _ => some b⟩

theorem push (g : Good c bs s) (t : Temp c bs s v) (room : v.bytes.length < v.capacity) (b : UInt8) :
    let ops := [pushByte v b]
    let next := s.edit ops
    Locations c.origin s.bytes ops ∧ Safe c ops ∧ Good c bs next ∧
      Temp c bs next (ByteVector.append v b) := by
  let e := pushByte v b
  let next := s.edit [e]
  have bytes : next.world = ByteVector.appended s.world v b := by
    unfold Mem.world ByteVector.appended view
    congr 1
    funext p
    change (HeaderFrame.apply s.bytes e p).getD 0 = ByteResize.store _ _ _ _
    simp only [HeaderFrame.apply,e,pushByte,Area.stop,ByteResize.store]
    by_cases eq : p = v.pointer+v.bytes.length
    · simp [eq]
    · simp [payload,eq,show ¬ (v.pointer+v.bytes.length ≤ p ∧ p < v.pointer+v.bytes.length+1) by omega]
  have ok : (ByteVector.append v b).valid next.world := bytes ▸ ByteVector.push t.valid room b
  obtain ⟨x,blk⟩ : ∃ x, v.block = some x := by
    cases h : v.block with
    | none => have cap := t.valid.2.2.2; rw [h] at cap; omega
    | some x => exact ⟨x,rfl⟩
  have hr := Arena.ownedReserved (t.own blk)
  have inside : (span e).within x.extent := by
    have larger := Footprint.payloadWithin ok (b:=x) blk
    have len := larger.2
    change v.pointer+(v.bytes++[b]).length ≤ x.extent.stop at len
    simp only [List.length_append,List.length_cons,List.length_nil] at len
    exact ⟨Nat.le_trans larger.1 (Nat.le_add_right ..),by simpa only [Nat.add_assoc] using len⟩
  have full := CallerStorage.transWithin inside (MappingLayout.logical _ _)
  have keep {area} (apart : (span e).separate area) : Agree s.bytes next.bytes area :=
    stays (ops:=[e]) (by simpa)
  have address : Address c.origin s.bytes e :=
    .runtime g.image g.geometry (t.mapped x blk) full (.inr (.inl ⟨_,_,hr,rfl⟩))
  refine ⟨.operation (batch:=[e]) (rest:=[]) (by simpa) .nil,
    by simpa [Safe] using subApart full (t.loans x blk),
    g.frame (keep (subframe full (g.geometry.metadata _ _ hr))) ?_
      (fun _ _ mem => keep (subframe full (t.separate g blk mem))),
    ok,?_,t.distinct,t.loans⟩
  · intro p k hp off small
    apply keep
    by_cases eq : p=x.base
    · subst p
      right
      change x.base+off+8 ≤ v.pointer+v.bytes.length
      rw [show v.pointer = x.base+16 by simp [Physical.Vector.pointer,blk]]
      omega
    · exact sepSub full (headerWord p k off small) (g.geometry.neighbors _ _ _ _ hr hp (Ne.symm eq))
  · intro a ha
    intro p lo hi
    have before := t.mapped a ha p lo hi
    change ∃ b, HeaderFrame.apply s.bytes e p = some b
    unfold HeaderFrame.apply
    split
    · exact ⟨b,rfl⟩
    · exact before

/-- A full vector calls resize. Each iteration then writes the
    byte from the source view, including on same-class growth. -/
inductive Room (rt : Runtime c) : Mem → Physical.Vector → List Edit → Mem → Physical.Vector → Prop where
  | space : v.bytes.length < v.capacity → Room rt s v [] s v
  | full : v.bytes.length = v.capacity → rt.resize s v ops h ep r b →
      Room rt s v ops ⟨h,ep,FieldExecution.run s.bytes ops,r⟩ ⟨v.bytes,ByteResize.grow v.capacity,some b⟩

inductive Copy (rt : Runtime c) (src : Nat) (xs : Bytes) :
    Nat → Mem → Physical.Vector → List Edit → Mem → Physical.Vector → Prop where
  | done : Copy rt src xs xs.length s v [] s v
  | push : i < xs.length → s.bytes (src+i) = some b → Room rt s v ops u w →
      Copy rt src xs (i+1) (u.edit [pushByte w b]) (ByteVector.append w b) rest last out →
      Copy rt src xs i s v (ops ++ [pushByte w b] ++ rest) last out

theorem roomFor (rt : Runtime c) (g : Good c bs s) (t : Temp c bs s v)
    (reserve : rt.reserve s.heap s.region (n+1)) :
    ∃ ops u w, Room rt s v ops u w ∧ Locations c.origin s.bytes ops ∧ Safe c ops ∧
      Good c bs u ∧ Temp c bs u w ∧ w.bytes = v.bytes ∧ w.bytes.length < w.capacity ∧
      rt.reserve u.heap u.region n ∧ u.bytes = FieldExecution.run s.bytes ops := by
  rcases Nat.lt_or_eq_of_le t.valid.2.1 with space|full
  · exact ⟨[],s,v,.space space,.nil,by simp [Safe],g,t,rfl,space,rt.weaken reserve (by omega),rfl⟩
  obtain ⟨ops,h,ep,r,b,call,loc,safe,good,temp,res⟩ := rt.grow g t full reserve
  exact ⟨_,_,_,.full full call,loc,safe,good,temp,rfl,by
    change v.bytes.length < ByteResize.grow v.capacity
    unfold ByteResize.grow; split <;> omega,res,rfl⟩

theorem copy (rt : Runtime c) (g : Good c bs s) (t : Temp c bs s v)
    (path : OwnedConstructor.NativeCopy xs i v.bytes bytes)
    (src : Readable s.bytes p xs) (fit : (memberSpan p xs).within c.request)
    (reserve : rt.reserve s.heap s.region (xs.length-i+n)) :
    ∃ ops u w, Copy rt p xs i s v ops u w ∧ Locations c.origin s.bytes ops ∧ Safe c ops ∧
      Good c bs u ∧ Temp c bs u w ∧ w.bytes = bytes ∧ rt.reserve u.heap u.region n ∧
      u.bytes = FieldExecution.run s.bytes ops := by
  generalize eq : v.bytes = acc at path
  induction path generalizing s v with
  | @finished i _ endAt =>
    subst i
    exact ⟨[],s,v,.done,.nil,by simp [Safe],g,t,eq,by simpa using reserve,rfl⟩
  | @push i b acc bytes inside indexed _ _ ih =>
    have load : s.bytes (p+i) = some b := (src i inside).trans ((List.getElem?_eq_getElem inside).symm.trans indexed)
    obtain ⟨ops,u,w,room,loc,safe,ok,temp,content,space,res,mem⟩ :=
      roomFor (n:=xs.length-(i+1)+n) rt g t (by rw [show xs.length-(i+1)+n+1 = xs.length-i+n by omega]; exact reserve)
    obtain ⟨atPush,away,after,vec⟩ := push ok temp space b
    have address := safe.cat away
    have same : (u.edit [pushByte w b]).bytes = FieldExecution.run s.bytes (ops ++ [pushByte w b]) := by
      simp only [Mem.edit,mem,FieldExecution.run,List.foldl_append]
    have read : Readable (u.edit [pushByte w b]).bytes p xs := by
      rw [same]
      exact borrowedBytes _ _ (fun e h => (subframe fit (address e h).1.symm).symm) src
    obtain ⟨rest,last,out,steps,later,dis,lastGood,lastVec,result,credit,post⟩ :=
      ih after vec read res (by simp only [ByteVector.append,content,eq])
    refine ⟨_,_,_,.push inside load room steps,appendLocations (appendLocations loc (mem ▸ atPush))
      (same ▸ later),address.cat dis,lastGood,lastVec,result,credit,?_⟩
    simpa only [same,FieldExecution.run,List.foldl_append] using post

end HeaderMemory
