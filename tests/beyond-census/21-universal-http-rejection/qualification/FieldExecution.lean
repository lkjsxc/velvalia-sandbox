import StatusCaller
import FieldLink

namespace FieldExecution
open Vva.HttpRejection Vva.HttpRejection.HeaderFrame Vva.HttpRejection.ResultCopy
open Physical HeapTrace CutHistory PoolLayout PhysicalRelease ByteRegion
open TextPrefix (Kind)
open Framing (ConnectionFlags)

abbrev run (m : BytesMem) (ops : List Edit) := ops.foldl HeaderFrame.apply m

def ordinary := HeaderFrameSites.body.filter (safe ownersAndFlags)

/-- Each runtime destination names the heap at its own operation. A dedicated
    release may touch the whole page-rounded mapping. -/
inductive Address (origin : Nat) (m : BytesMem) (e : Edit) : Prop where
  | localSite (s : Store) : s ∈ ordinary → e.area = s.2.shift origin → Address origin m e
  | lower : e.area.stop ≤ origin → Address origin m e
  | runtime {h : OwnerExit.Heap} (image : Image h m r) (g : Geometry h ⟨origin,9944⟩)
      (mapped : MappedCapacity.Backed m buffer)
      (fit : (⟨e.area.start,e.area.size⟩ : Span).within buffer)
      (whereAt : buffer = tableArea ∨ (∃ p k, Arena.reserved h p k ∧ buffer = occupied p k) ∨
        (buffer = RegionHistory.tail r ∧ RegionHistory.Held h r ∧
          MappingLayout.Free h ⟨origin,9944⟩ buffer)) : Address origin m e
  | grant {h : OwnerExit.Heap} (image : Image h m r) (g : Geometry h ⟨origin,9944⟩)
      (free : MappingLayout.Free h ⟨origin,9944⟩ buffer) (whole : buffer = ⟨e.area.start,e.area.size⟩)
      (page : buffer.base % 4096 = 0 ∧ buffer.bytes % 4096 = 0)
      (mapped : MappedCapacity.Backed (HeaderFrame.apply m e) buffer) : Address origin m e

theorem coverage (a : Address origin m e) : Covered ordinary origin e := by
  cases a with
  | localSite s mem eq => exact .localStore s mem eq
  | lower low => exact .nested low
  | runtime _ g _ fit loc =>
    apply HeaderCallReturn.heapEdit _ g fit
    rcases loc with tab|obj|⟨_,_,free⟩
    · exact Or.inl tab
    · exact Or.inr (Or.inl obj)
    · exact Or.inr (Or.inr free)
  | grant _ g free whole _ _ =>
    apply HeaderCallReturn.heapEdit _ g _ (Or.inr (Or.inr free))
    rw [whole]; exact ⟨Nat.le_refl _,Nat.le_refl _⟩

inductive Locations (o : Nat) : BytesMem → List Edit → Prop where
  | nil : Locations o m []
  | operation : (∀ e ∈ batch, Address o m e) → Locations o (run m batch) rest → Locations o m (batch ++ rest)

theorem locationsCovered (trace : Locations o m ops) : ∀ e ∈ ops, Covered ordinary o e := by
  induction trace with
  | nil => simp
  | operation batch _ ih =>
    intro e mem
    rcases List.mem_append.mp mem with atHead|later
    · exact coverage (batch e atHead)
    · exact ih e later

theorem inBody (h : Covered ordinary origin e) : Covered HeaderFrameSites.body origin e := by
  cases h with
  | localStore s mem eq => exact .localStore s (List.mem_filter.mp mem).1 eq
  | nested low => exact .nested low
  | external sep => exact .external sep

def outer (o : Nat) := o+10312
def relativeSlot : Kind → Nat
  | .lastEvent => 7544 | .desk => 7576 | .authorization => 7608

theorem slotAt (k : Kind) : slot (outer o) k = o+relativeSlot k := by
  cases k <;> simp [outer,slot,relativeSlot]

def flagsAt (o : Nat) (m : BytesMem) (f : ConnectionFlags) :=
  m (o+7543) = some (if f.1 then 1 else 0) ∧ m (o+7542) = some (if f.2 then 1 else 0)

theorem unchanged {m : BytesMem} (addr : Locations o m ops) :
    wordFrame (outer o) (ReturnedStatus.words m) (ReturnedStatus.words (run m ops)) ∧
    ∀ f, flagsAt o m f → flagsAt o (run m ops) f := by
  have ok : ordinary.all (safe ownersAndFlags) = true :=
    List.all_eq_true.mpr (fun _ mem => (List.mem_filter.mp mem).2)
  have atCell := HeaderFrame.preserves ok (origin:=o)
  have bound := locationsCovered addr
  constructor
  · intro k n hn
    apply CallerFrames.sameLoad
    intro i hi
    have member : (⟨relativeSlot k,32⟩ : Area) ∈ ownersAndFlags := by cases k <;> decide
    have h := atCell _ member (by cases k <;> decide) ops bound m (n+i) (by
      simp only [List.mem_cons,List.not_mem_nil,or_false] at hn; dsimp; omega)
    simpa only [slotAt,Nat.add_assoc] using h
  · intro f old
    have h := atCell ⟨7542,2⟩ (by decide) (by decide) ops bound m
    exact ⟨(h 1 (by decide)).trans old.1,(h 0 (by decide)).trans old.2⟩

def store (p n value : Nat) : Edit :=
  ⟨⟨p,n⟩,fun q => some (UInt8.ofNat (value / 256^(q-p)))⟩

def descriptor (o : Nat) (k : Kind) (v : Physical.Vector) :=
  let p := o+relativeSlot k
  [store p 8 1,store (p+8) 8 v.pointer,store (p+16) 8 v.bytes.length,store (p+24) 8 v.capacity]

theorem descriptorWrites (m : BytesMem) :
    run m (descriptor o k v) = SlotBytes.writeDescriptor m (slot (outer o) k) v := by
  rw [slotAt]; rfl

def setFlags (o : Nat) (f : ConnectionFlags) :=
  [store (o+7543) 1 (if f.1 then 1 else 0),store (o+7542) 1 (if f.2 then 1 else 0)]

theorem setFlagsAt (m : BytesMem) (f : ConnectionFlags) : flagsAt o (run m (setFlags o f)) f := by
  rcases f with ⟨x,y⟩
  cases x <;> cases y <;> simp [flagsAt,run,setFlags,HeaderFrame.apply,store,Area.stop]

theorem coversStore (pc rel width : Nat) (s : (pc,⟨rel,width⟩) ∈ HeaderFrameSites.body) :
    Covered HeaderFrameSites.body o (store (o+rel) width val) := .localStore _ s rfl

private def installPc : Kind → Nat
  | .authorization => HeaderFrameSites.installOwner0 | .desk => HeaderFrameSites.installOwner1 | .lastEvent => HeaderFrameSites.installOwner2

theorem descriptorSites (k : Kind) (mem : e ∈ descriptor o k v) : Covered HeaderFrameSites.body o e := by
  simp only [descriptor,List.mem_cons,List.not_mem_nil,or_false] at mem
  rcases mem with rfl|rfl|rfl|rfl
  · exact coversStore (installPc k) _ _ (by cases k <;> decide)
  all_goals simp only [Nat.add_assoc]
  · exact coversStore (installPc k+3) _ _ (by cases k <;> decide)
  · exact coversStore (installPc k+7) _ _ (by cases k <;> decide)
  · exact coversStore (installPc k+11) _ _ (by cases k <;> decide)

theorem flagSites (f : ConnectionFlags) (mem : e ∈ setFlags o f) : Covered HeaderFrameSites.body o e := by
  simp only [setFlags,List.mem_cons,List.not_mem_nil,or_false] at mem
  rcases mem with rfl|rfl
  · exact coversStore HeaderFrameSites.writeFlag0 _ _ (by decide)
  · exact coversStore HeaderFrameSites.writeFlag1 _ _ (by decide)

theorem flagsKeepWords (m : BytesMem) : wordFrame (outer o) (ReturnedStatus.words m)
    (ReturnedStatus.words (run m (setFlags o f))) := by
  intro k n hn
  apply CallerFrames.sameLoad
  intro i hi
  cases k <;> simp [slotAt,relativeSlot,setFlags,run,HeaderFrame.apply,store,Area.stop] <;>
    split <;> first | omega | split <;> first | omega | rfl

theorem installKeepsFlags (m : BytesMem) (was : flagsAt o m f) :
    flagsAt o (run m (descriptor o k v)) f := by
  cases k <;> simpa [flagsAt,descriptor,relativeSlot,run,HeaderFrame.apply,store,Area.stop] using was

/-- Projection of the five initialization stores. Empty options only
    initialize their tag. Their pointer, length and capacity remain arbitrary. -/
def initialStores (o : Nat) := [store (o+7608) 8 0,store (o+7576) 8 0,store (o+7544) 8 0] ++
  setFlags o (false,false)

theorem initialSites (mem : e ∈ initialStores o) : Covered HeaderFrameSites.body o e := by
  simp only [initialStores,setFlags,List.cons_append,List.nil_append,List.mem_cons,List.not_mem_nil,or_false] at mem
  rcases mem with rfl|rfl|rfl|rfl|rfl
  · exact coversStore HeaderFrameSites.initOwner0 _ _ (by decide)
  · exact coversStore HeaderFrameSites.initOwner1 _ _ (by decide)
  · exact coversStore HeaderFrameSites.initOwner2 _ _ (by decide)
  · exact coversStore HeaderFrameSites.initFlag0 _ _ (by decide)
  · exact coversStore HeaderFrameSites.initFlag1 _ _ (by decide)

theorem initialized (m : BytesMem) (w : World) :
    let t := run m (initialStores o)
    flagsAt o t (false,false) ∧ Trace (outer o) (fun _ => none) w (ReturnedStatus.words t) := by
  constructor
  · dsimp only [initialStores,run]; rw [List.foldl_append]; exact setFlagsAt _ _
  · apply Trace.start
    intro k
    cases k <;> simp [slotAt,relativeSlot,ReturnedStatus.words,initialStores,setFlags,run,HeaderFrame.apply,
      store,Area.stop,loadLE]

/-- At each cut the same vector (including its placement epoch) represents a
    retained owner. Validity in both physical worlds recovers the byte frame. -/
theorem retained (before : Valid bs w) (after : Valid bs t) : Stable bs w t := by
  have atBlock {j b} (mem : Blocks bs j b) :
      OwnerExit.owned t.heap b.base b.cls ∧ t.epoch b.base = w.epoch b.base := by
    obtain ⟨v,hv,blk⟩ := mem
    have old := (before j v hv).2.2.2
    have now := (after j v hv).2.2.2
    rw [blk] at old now
    exact ⟨now.1,now.2.1.trans old.2.1.symm⟩
  exact ⟨fun _ _ h _ => (atBlock h).1,fun _ _ h => (atBlock h).2,
    fun j v haveV i hi => ((after j v haveV).2.2.1 i hi).trans ((before j v haveV).2.2.1 i hi).symm⟩

/-- Local actions finish after ordinary stores, with an optional connection
    merge or four descriptor stores. The allocated vector and retained banks
    are checked at the resulting memory. -/
inductive Action (o : Nat) : Event → State → BytesMem → ConnectionFlags →
    State → BytesMem → ConnectionFlags → List Edit → Prop where
  | pass (ok : Valid bs w) (live : Valid bs (view h ep (run m ops))) (addr : Locations o m ops) :
      Action o .pass ⟨bs,w,pr⟩ m f ⟨bs,view h ep (run m ops),pr⟩ (run m ops) f ops
  | connection (found : ConnectionFlags) (ok : Valid bs w) (addr : Locations o m ops)
      (live : Valid bs (view h ep (run m (ops ++ setFlags o (MixedPrefix.mergeFlags f found))))) :
      Action o .pass ⟨bs,w,pr⟩ m f ⟨bs,view h ep (run m (ops ++ setFlags o (MixedPrefix.mergeFlags f found))),pr⟩
        (run m (ops ++ setFlags o (MixedPrefix.mergeFlags f found))) (MixedPrefix.mergeFlags f found)
        (ops ++ setFlags o (MixedPrefix.mergeFlags f found))
  | duplicate (ok : Valid bs w) (live : Valid bs (view h ep (run m ops))) (addr : Locations o m ops) :
      Action o (.duplicate k) ⟨bs,w,pr⟩ m f ⟨bs,view h ep (run m ops),pr⟩ (run m ops) f ops
  | failed (x : Block) (own : OwnerExit.owned w.heap x.base x.cls)
      (dis : ∀ j b, Blocks bs j b → x.extent.separate b.extent) (ok : Valid bs w)
      (live : Valid bs (retire w x (payload (run m ops)))) (addr : Locations o m ops) :
      Action o (.failed k) ⟨bs,w,pr⟩ m f ⟨bs,retire w x (payload (run m ops)),pr⟩ (run m ops) f ops
  | install (v : Physical.Vector) (addr : Locations o m ops) (ok : Valid bs w)
      (live : Valid bs (view h ep (run m (ops ++ descriptor o k v))))
      (valid : v.valid (view h ep (run m (ops ++ descriptor o k v))))
      (mapped : ∀ b, v.block = some b → MappedCapacity.Backed (run m (ops ++ descriptor o k v)) b.extent)
      (distinct : ∀ j a b, v.block = some a → Blocks bs j b → a.base ≠ b.base)
      (heap : Warm.History h) :
      Action o (.install k v.bytes) ⟨bs,w,pr⟩ m f
        ⟨insert bs k v,view h ep (run m (ops ++ descriptor o k v)),Footprint.putWords pr (slot (outer o) k) v⟩
        (run m (ops ++ descriptor o k v)) f (ops ++ descriptor o k v)

private theorem descriptorCongr (kept : wordFrame (outer o) (ReturnedStatus.words m) (ReturnedStatus.words t))
    (ok : v.valid w) :
    wordFrame (outer o) (ReturnedStatus.words (SlotBytes.writeDescriptor m (slot (outer o) k) v))
      (ReturnedStatus.words (SlotBytes.writeDescriptor t (slot (outer o) k) v)) := by
  intro j n hn
  have fits : 10304 ≤ outer o := by unfold outer; omega
  by_cases eq : j=k
  · subst j
    obtain ⟨p,l,c⟩ := SlotBytes.bounds ok
    have a := SlotBytes.installed (pre:=m) (p:=slot (outer o) k) p l c
    have b := SlotBytes.installed (pre:=t) (p:=slot (outer o) k) p l c
    simp only [List.mem_cons,List.not_mem_nil,or_false] at hn
    rcases hn with rfl|rfl|rfl|rfl
    · exact b.1.trans a.1.symm
    · exact b.2.1.trans a.2.1.symm
    · exact b.2.2.1.trans a.2.2.1.symm
    · exact b.2.2.2.trans a.2.2.2.symm
  · have bound : n≤24 := by simp only [List.mem_cons,List.not_mem_nil,or_false] at hn; omega
    unfold ReturnedStatus.words
    rw [SlotBytes.slotFrame fits eq n bound,SlotBytes.slotFrame fits eq n bound]
    exact kept j n hn

private theorem ranges {ops : List Edit} (addr : Locations o m ops) :
    ∀ e ∈ ops, Covered HeaderFrameSites.body o e := fun e mem => inBody (locationsCovered addr e mem)

theorem splice (act : Action o ev s m f t post g ops) (flags : flagsAt o m f)
    (tailRun : SlotHistory.Replay (outer o) es t post last final) :
    SlotHistory.Replay (outer o) (ev::es) s m last final ∧ flagsAt o post g ∧
    (∀ e ∈ ops, Covered HeaderFrameSites.body o e) ∧ post = run m ops := by
  cases act with
  | pass ok live addr =>
    have keep := unchanged addr
    exact ⟨.pass (retained ok live) keep.1 tailRun, keep.2 _ flags, ranges addr,rfl⟩
  | duplicate ok live addr =>
    have keep := unchanged addr
    exact ⟨.duplicate (retained ok live) keep.1 tailRun, keep.2 _ flags, ranges addr,rfl⟩
  | failed x own dis ok live addr =>
    have keep := unchanged addr
    exact ⟨.failed own dis (retained ok live).frame keep.1 tailRun,keep.2 _ flags,ranges addr,rfl⟩
  | connection found ok addr live =>
    have keep := unchanged addr
    refine ⟨.pass (retained ok live) ?_ tailRun,?_,?_,rfl⟩
    · dsimp only [run]; rw [List.foldl_append]
      exact SlotHistory.chain keep.1 (flagsKeepWords _)
    · dsimp only [run]; rw [List.foldl_append]; exact setFlagsAt _ _
    · intro e h
      rcases List.mem_append.mp h with a|b
      · exact ranges addr e a
      · exact flagSites _ b
  | install v addr ok live valid mapped distinct heap =>
    rename_i bs w h ep k pr
    have fresh : Fresh bs v := by
      intro j a b placed prior
      have fact := valid.2.2.2
      rw [placed] at fact
      exact (Warm.warm heap).inventory _ _ _ _ (Arena.ownedReserved fact.1)
        (Arena.ownedReserved (PoolInstall.bankOwn live prior)) (distinct _ _ _ placed prior)
    have keep := unchanged addr
    refine ⟨.install v (retained ok live) valid fresh ?_ tailRun,?_,?_,rfl⟩
    · dsimp only [run]; rw [List.foldl_append]
      rw [show List.foldl HeaderFrame.apply _ (descriptor o k v) = _ from descriptorWrites _]
      exact descriptorCongr keep.1 valid
    · dsimp only [run]; rw [List.foldl_append]; exact installKeepsFlags _ (keep.2 _ flags)
    · intro e h
      rcases List.mem_append.mp h with a|b
      · exact ranges addr e a
      · exact descriptorSites _ b

inductive Fields (o : Nat) : List Event → State → BytesMem → ConnectionFlags →
    State → BytesMem → ConnectionFlags → List Edit → Prop where
  | nil : Fields o [] s m f s m f []
  | cons : Action o ev s m f t mid g first → Fields o es t mid g last post final rest →
      Fields o (ev::es) s m f last post final (first ++ rest)

theorem replay (fields : Fields o es s m f last post g ops) (flags : flagsAt o m f) :
    SlotHistory.Replay (outer o) es s m last post ∧ flagsAt o post g ∧
      (∀ e ∈ ops, Covered HeaderFrameSites.body o e) ∧ post = run m ops := by
  induction fields with
  | nil => exact ⟨.nil,flags,by simp,rfl⟩
  | cons one _ ih =>
    have head := splice one flags .nil
    obtain ⟨tailRun,lastFlags,tailCovered,lastAt⟩ := ih head.2.1
    have full := splice one flags tailRun
    refine ⟨full.1,lastFlags,?_,?_⟩
    · intro e mem
      rcases List.mem_append.mp mem with a|b
      · exact full.2.2.1 e a
      · exact tailCovered e b
    · simpa only [run,List.foldl_append,← full.2.2.2] using lastAt

def Outcome (o base : Nat) (owners : TextPrefix.Owners) (last : State) (pre : BytesMem)
    (region : PoolLayout.Region) (r : ParserBoundary.RegistersIn) (why : RawPrefix.Cause)
    (c : Certificate image lo hi (HeaderCallReturn.linkedCopySite why) (2^32-9912) (2^32-RawPrefix.sourceOffset why))
    (g : ConnectionFlags) : Prop :=
    let slots := RawPrefix.slots (outer o) owners (ptr last.bank)
    flagsAt o pre g ∧ ∃ fin out, PhysicalRelease.run (slots.map Prod.fst) ⟨last.world.heap,pre⟩ =
      some (fin,HttpOptionRelease.calls slots) ∧
      (∀ x, x≠0 → (OwnerExit.live fin.heap x ↔ OwnerExit.live last.world.heap x ∧ x∉HttpOptionRelease.calls slots)) ∧
      Image fin.heap fin.memory region ∧ CallerReturn.leave c fin.memory base r.pc = some (out,CallerReturn.savedRegs r) ∧
      resultHeader out.memory r.dest 400 ∧ out.directionFlag=false ∧ out.ax=0

theorem returned {why : RawPrefix.Cause} {last : State} {r : ParserBoundary.RegistersIn}
    (baseAt : base = o+8)
    (fields : Fields o events s init f last pre g ops) (flags : flagsAt o init f)
    (plan : Plan (ownerView s.bank) events owners)
    (start : Trace (outer o) s.bank s.world s.words)
    (projected : wordFrame (outer o) s.words (ReturnedStatus.words init))
    (imageAt : Image last.world.heap pre region) (geometry : Geometry last.world.heap (ParserCleanup.window base))
    (saved : CallerReturn.Saved init base r) (tag : resultHeader pre (base+9920-RawPrefix.sourceOffset why) 400)
    (c : Certificate image lo hi (HeaderCallReturn.linkedCopySite why) (2^32-9912) (2^32-RawPrefix.sourceOffset why))
    (room : base+9936<2^64) (width : r.dest+224<2^64)
    (dest : (ParserBoundary.frame base).stop+8 ≤ r.dest ∨ r.dest+224 ≤ base) :
    Outcome o base owners last pre region r why c g := by
  obtain ⟨history,finalFlags,covered,atCut⟩ := replay fields flags
  have baseOuter : outer o = base+10304 := by unfold outer; omega
  unfold Outcome
  rw [baseOuter] at start projected history ⊢
  exact ⟨finalFlags,HeaderCallReturn.returned baseAt ops covered atCut plan start projected history imageAt
    geometry saved tag c room width dest⟩

/-- Specialization to the emitted status caller, using its hidden destination
    and the three empty tags and clear flags at the first header iteration. -/
theorem statusReturned {why : RawPrefix.Cause} {last : State}
    (baseAt : base = o+8) (w : World)
    (fields : Fields o events ⟨fun _ => none,w,ReturnedStatus.words (run m (initialStores o))⟩
      (run m (initialStores o)) (false,false) last pre g ops)
    (plan : Plan (ownerView (fun _ => none)) events owners)
    (saved : CallerReturn.Saved m base (StatusCaller.registers base bx r14 r15))
    (imageAt : Image last.world.heap pre region) (geometry : Geometry last.world.heap (ParserCleanup.window base))
    (tag : resultHeader pre (base+9920-RawPrefix.sourceOffset why) 400)
    (c : Certificate image lo hi (HeaderCallReturn.linkedCopySite why) (2^32-9912) (2^32-RawPrefix.sourceOffset why))
    (top : base+10304 < 2^64) :
    Outcome o base owners last pre region (StatusCaller.registers base bx r14 r15) why c g := by
  have ready := initialized (o:=o) m w
  have saved' := CallerReturn.carry saved (baseAt ▸ HeaderCallReturn.kept (initialStores o) m (fun _ h => initialSites h))
  exact returned baseAt fields ready.1 plan ready.2 (SlotHistory.sameWords _) imageAt geometry saved' tag c
    (by omega) (by change base+10032+224 < 2^64; omega) (Or.inl (by change base+9928+8 ≤ base+10032; omega))

def span (e : Edit) : Span := ⟨e.area.start,e.area.size⟩

/-- The allocator uses the whole occupied span for the writing block.
    A caller loan may occupy just the initialized part of another block. -/
theorem otherOwner {held : Block} (geometry : Geometry h stack) (dst : Arena.reserved h b k)
    (src : OwnerExit.owned h held.base held.cls) (different : b ≠ held.base)
    (fits : (span e).within (occupied b k)) (borrowed : wire.within held.extent) :
    (span e).separate wire :=
  sepSub fits borrowed (geometry.neighbors b k held.base held.cls dst (Arena.ownedReserved src) different)

theorem borrowedBytes (m : BytesMem) (edits : List Edit)
    (apart : ∀ e ∈ edits, (span e).separate (memberSpan p xs))
    (rd : Readable m p xs) : Readable (run m edits) p xs := by
  apply PoolInstall.keepReadable rd
  clear rd
  induction edits generalizing m with
  | nil => exact fun _ _ _ => rfl
  | cons e rest ih =>
    apply agreeTrans (m':=HeaderFrame.apply m e) _ (ih (m:=HeaderFrame.apply m e)
      (fun x hx => apart x (List.mem_cons_of_mem _ hx)))
    intro q low high
    have dis := apart e (by simp)
    change e.area.start+e.area.size ≤ p ∨ p+xs.length ≤ e.area.start at dis
    change p ≤ q at low
    change q < p+xs.length at high
    simp [HeaderFrame.apply,Area.stop,show ¬ (e.area.start ≤ q ∧ q < e.area.start+e.area.size) by omega]

/-- Begin with the two loans and saved words produced by StatusCaller.guarded.
    The prefix ends before the initial owner stores. Slot initialization and the field transactions
    all run from that memory. Coverage of the prefix and the destinations of
    writes relative to both borrowed ranges are local execution premises. -/
theorem fromEntry {why : RawPrefix.Cause} {last : State} (baseAt : base = o+8) (w : World)
    (entry : BytesMem) (beforeFields : List Edit)
    (saved : CallerReturn.Saved entry base (StatusCaller.registers base bx r14 r15))
    (wire : JoinedEntry.QualifiedLoan entry h (StatusCaller.scratch base) p request)
    (methods : JoinedEntry.QualifiedLoan entry h (StatusCaller.scratch base) a StatusCaller.allow)
    (prefixSites : ∀ e ∈ beforeFields, FieldLink.Range o (span e))
    (fields : Fields o events
      ⟨fun _ => none,w,ReturnedStatus.words (run (run entry beforeFields) (initialStores o))⟩
      (run (run entry beforeFields) (initialStores o)) (false,false) last pre g ops)
    (borrows : ∀ e ∈ beforeFields ++ initialStores o ++ ops,
      (span e).separate (memberSpan p request) ∧ (span e).separate (memberSpan a StatusCaller.allow))
    (plan : Plan (ownerView (fun _ => none)) events owners)
    (imageAt : Image last.world.heap pre region) (geometry : Geometry last.world.heap (ParserCleanup.window base))
    (tag : resultHeader pre (base+9920-RawPrefix.sourceOffset why) 400)
    (c : Certificate image lo hi (HeaderCallReturn.linkedCopySite why) (2^32-9912) (2^32-RawPrefix.sourceOffset why))
    (top : base+10304 < 2^64) :
    Readable pre p request ∧ Readable pre a StatusCaller.allow ∧
      Outcome o base owners last pre region (StatusCaller.registers base bx r14 r15) why c g := by
  let convert (e : Edit) : ExitFrame.Edit := ⟨span e,e.byte⟩
  have prefixFrame := FieldLink.kept (m:=entry) (beforeFields.map convert) (anchor:=o) (by
    intro edit mem
    obtain ⟨e,he,rfl⟩ := List.mem_map.mp mem
    exact prefixSites e he)
  have saved' : CallerReturn.Saved (run entry beforeFields) base (StatusCaller.registers base bx r14 r15) := by
    apply CallerReturn.carry saved
    simpa [baseAt,List.foldl_map,convert,run,HeaderFrame.apply,ExitFrame.apply,span,Span.stop,Area.stop] using prefixFrame
  have flags := (initialized (o:=o) (run entry beforeFields) w).1
  have atCut := (replay fields flags).2.2.2
  have same : pre = run entry (beforeFields ++ initialStores o ++ ops) := by
    simpa only [run,List.foldl_append] using atCut
  exact ⟨same ▸ borrowedBytes entry _ (fun e he => (borrows e he).1) wire.1,
    same ▸ borrowedBytes entry _ (fun e he => (borrows e he).2) methods.1,
    statusReturned baseAt w fields plan saved' imageAt geometry tag c top⟩

#print axioms fromEntry
end FieldExecution
