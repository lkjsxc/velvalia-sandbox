import PointFacts
import AllocatorNativeSource

/-! Restricted point semantics for one admitted, non-Copy vector loop.
    The allocation epoch is a ghost observation, not an extra descriptor word.
    The initial null allocation is modeled separately from formal6's non-null
    push. Host placement and the projection from real execution are explicit
    boundaries; no invariant is supplied by a caller at a push site. -/
namespace Vva.VectorPoint
open MovingVec AllocatorRefinement PointFacts

structure Frame where
  heap : Heap
  desc : Descriptor
  counter : Nat
  origin : Nat
  receiver : Option Nat
  pending : Option Elem
  sharedLoan : Option Loan
  deriving DecidableEq, Repr

def capAt (n : Nat) : Nat := if n ≤ 4 then 4 else 8

/-- The complete current observation. Origin is the descriptor local;
    the pointer includes its current allocation incarnation. The old
    capacity equality is needed for the one growing visit (not assumed
    for arbitrary allocator requests). -/
structure Live (s : Frame) (n : Nat) : Prop where
  positive : 0 < n
  bounded : n ≤ 6
  length : s.desc.length = n
  capacity : s.desc.capacity = capAt n
  heap : WellFormed s.heap
  backing : ∃ a b, DescriptorValid s.heap s.desc a b ∧
    b.cells = List.range n ∧ (n ≤ 4 → b.capacity = 32)
  noShared : s.sharedLoan = none

def Idle (s : Frame) : Prop := s.receiver = none ∧ s.pending = none
def Armed (s : Frame) : Prop := s.receiver.isSome = true ∧ s.pending = some s.counter

def ghost (s : Frame) : Ghost :=
  ⟨some s.desc.pointer.epoch, List.range s.desc.length, s.pending.toList, [],
    s.sharedLoan, 0⟩

/-- Derive the previously external formal6 preconditions, including
    ownership inventory and absence of live shared loans. The pending
    resource identity is constructed from the fresh loop counter. -/
theorem hypotheses {s : Frame} (h : Live s s.counter) (armed : Armed s) :
    ∃ a b, DescriptorValid s.heap s.desc a b ∧
      b.cells = List.range s.counter ∧ (s.counter ≤ 4 → b.capacity = 32) ∧
      WellFormed s.heap ∧ Valid ⟨s.heap.payload, ghost s⟩ ∧
      Exclusive (ghost s) s.desc.pointer.epoch ∧
      (ghost s).pending = [s.counter] := by
  obtain ⟨a,b,dv,he,hcap⟩ := h.backing
  refine ⟨a,b,dv,he,hcap,h.heap,?_,⟨rfl,h.noShared⟩,?_⟩
  · refine ⟨⟨h.heap.fresh, b, dv.backing, by simpa [ghost,h.length] using he, ?_⟩, ?_, ?_⟩
    · exact (h.heap.metadata _ _ _ dv.header dv.backing).2.2.2.2.2.2
    · have n := h.bounded
      have cases : s.counter = 0 ∨ s.counter = 1 ∨ s.counter = 2 ∨ s.counter = 3 ∨ s.counter = 4 ∨ s.counter = 5 ∨ s.counter = 6 := by omega
      rcases cases with hc|hc|hc|hc|hc|hc|hc <;> simp only [ghost,Ghost.inventory,armed.2,Option.toList, h.length, hc] <;> decide
    · intro l hl
      simp [ghost,h.noShared] at hl
  · simp [ghost, armed.2]

def emptyHeap : Heap := ⟨⟨0,[]⟩,[]⟩

def seed (base : Nat) : Frame :=
  ⟨(allocEffect emptyHeap base 1).setPayload 0 ⟨32,[0]⟩,
   ⟨⟨base+16,0⟩,1,4⟩,1,0,none,none,none⟩

def InitialPlacement (base : Nat) : Prop :=
  0 < base ∧ base % 8 = 0 ∧ base + 16 + 32 ≤ maxWord

/-- Entry: vec_new, move to local 1, construct Item(0), exclusive borrow,
    null growth to four elements (32 bytes), move the one element, and
    initialize loop counter to 1. No pre-existing heap fact is assumed. -/
theorem seed_live (base : Nat) (place : InitialPlacement base) : Live (seed base) 1 := by
  let a := newHeader base 1
  let b : Block := ⟨32,[0]⟩
  have valid : a.valid b := by
    rcases place with ⟨pos,align,extent⟩
    exact ⟨by change 1 ≤ 59; decide,rfl,rfl,pos,align,extent,by change 8 ≤ 32; decide⟩
  have wf : WellFormed (seed base).heap := by
    constructor
    · intro p hp
      have hn : p ≠ 0 := by
        change 1 ≤ p at hp; exact Nat.ne_of_gt (Nat.lt_of_lt_of_le (by decide : 0 < 1) hp)
      simp [seed,allocEffect,emptyHeap,Heap.alloc,Heap.setPayload,Mem.alloc,Mem.get,Mem.put,findBlock,hn]
    · intro p
      by_cases hp : p = 0 <;>
        simp [seed,allocEffect,emptyHeap,Heap.alloc,Heap.setPayload,Heap.setHeader,
          Heap.header,findHeader,Mem.alloc,Mem.get,Mem.put,findBlock,hp]
    · intro p aa bb ha hb
      by_cases hp : p = 0
      · subst p
        change some a = some aa at ha
        change some b = some bb at hb
        cases ha; cases hb
        exact valid
      · simp [seed,allocEffect,emptyHeap,Heap.alloc,Heap.setPayload,Heap.setHeader,
          Heap.header,findHeader,hp] at ha
    · intro p q aa bb cc dd hn ha _ hc _
      by_cases hp : p = 0
      · subst p
        have hq : q ≠ 0 := Ne.symm hn
        simp [seed,allocEffect,emptyHeap,Heap.alloc,Heap.setPayload,Heap.setHeader,
          Heap.header,findHeader,hq] at hc
      · simp [seed,allocEffect,emptyHeap,Heap.alloc,Heap.setPayload,Heap.setHeader,
          Heap.header,findHeader,hp] at ha
  exact ⟨by decide,by decide,rfl,rfl,wf,
    ⟨a,b,⟨rfl,rfl,rfl,rfl,by change 1 ≤ 4; decide,by change 4 * 8 ≤ 32; decide⟩,rfl,fun _ => rfl⟩,rfl⟩

/-- The separately modeled initial allocation invokes the same host allocate
    law and native move/store schedule, not the non-null reallocate theorem.
    Failure is terminal before the loop and has no entry edge. -/
theorem seed_effect {host : Host} {ops : NativeOps} (hlaws : HostLaws host)
    (nlaws : NativeLaws ops) (base : Nat) :
    finishPush ops (host.allocate emptyHeap base 1) ⟨⟨base+16,0⟩,0,4⟩ 0 0 =
      some (.pushed (seed base).heap (seed base).desc) := by
  rw [host_eq hlaws,native_eq nlaws]
  simp [finishPush,referenceNative,writeEffect,Heap.resolve,rawAppend,seed,
    referenceHost,allocEffect,emptyHeap,Heap.alloc,Heap.setHeader,Heap.header,
    findHeader,Mem.alloc,Mem.get,Mem.put,findBlock,newHeader,classCapacity,stride,
    storeLength,Heap.setPayload]

def arm (s : Frame) (origin receiver : Nat) : Frame :=
  {s with origin := origin, receiver := some receiver, pending := some s.counter}
def published (s : Frame) (h : Heap) (d : Descriptor) : Frame :=
  {s with heap := h, desc := d, receiver := none, pending := none}

theorem arm_live {s : Frame} {n : Nat} (h : Live s n) (origin receiver : Nat) : Live (arm s origin receiver) n := by
  exact ⟨h.positive,h.bounded,h.length,h.capacity,h.heap,h.backing,h.noShared⟩

theorem counter_live {s : Frame} {n c : Nat} (h : Live s n) :
    Live {s with counter := c} n :=
  ⟨h.positive,h.bounded,h.length,h.capacity,h.heap,h.backing,h.noShared⟩

theorem full_count {s : Frame} (h : Live s s.counter) (guard : s.counter < 6)
    (full : s.desc.length = s.desc.capacity) :
    s.counter = 4 := by
  have hh := h.length
  have hc := h.capacity
  unfold capAt at hc
  split at hc <;> omega

theorem room_count {s : Frame} (h : Live s s.counter) (guard : s.counter < 6)
    (notFull : s.desc.length ≠ s.desc.capacity) :
    s.desc.length < s.desc.capacity ∧ capAt (s.counter+1) = capAt s.counter := by
  have hh := h.length
  have hc := h.capacity
  by_cases small : s.counter ≤ 4
  · have cap4 : s.desc.capacity = 4 := by simpa [capAt,small] using hc
    have lt : s.counter < 4 := by omega
    have next : s.counter+1 ≤ 4 := by omega
    exact ⟨by omega,by simp [capAt,small,next]⟩
  · have cap8 : s.desc.capacity = 8 := by simpa [capAt,small] using hc
    have next : ¬ s.counter+1 ≤ 4 := by omega
    exact ⟨by omega,by simp [capAt,small,next]⟩

/-- Formal6's actual native non-full branch, with the same word and move
    assumptions. It does not call reallocate. Derive the new point fact
    from the current initialized prefix and the exact old length. -/
theorem nonfull {s : Frame} (h : Live s s.counter) (guard : s.counter < 6)
    (notFull : s.desc.length ≠ s.desc.capacity)
    {runtime : List String} {text : NativeText}
    (decoded : decode runtime = some good) (recognized : nativeRecognized text = true)
    {host : Host} {ops : NativeOps} (nlaws : NativeLaws ops) (choice : Choice) (base : Nat) :
    ∃ t d, boundNativePush runtime text host ops s.heap s.desc s.counter choice base =
      some (.pushed t d) ∧ Live (published s t d) (s.counter+1) ∧
      d.pointer = s.desc.pointer := by
  obtain ⟨a,b,dv,he,hcap⟩ := h.backing
  obtain ⟨room,sameCap⟩ := room_count h guard notFull
  have hlen := dv.length
  have hroom : (b.cells.length+1)*stride ≤ b.capacity := by
    have extent := dv.extent
    unfold stride at *
    omega
  let b' : Block := {b with cells := b.cells ++ [s.counter]}
  let t := s.heap.setPayload s.desc.pointer.epoch b'
  let d := storeLength s.desc (s.desc.length+1)
  have hb : t.payload.get d.pointer.epoch = some b' := by simp [t,d,storeLength,Heap.setPayload]
  have pref : b'.cells = List.range (s.counter+1) := by simp [b',he,List.range_succ]
  have wf := append_wellFormed h.heap dv.header dv.backing s.counter hroom
  have dv' : DescriptorValid t d a b' := by
    refine ⟨dv.header,dv.pointer,hb,?_,?_,dv.extent⟩
    · simp [d,storeLength,b',hlen]
    · simp [d,storeLength]; omega
  have hwrite := writeEffect_eq dv.header dv.pointer dv.backing s.counter hroom
  rw [← hlen] at hwrite
  refine ⟨t,d,?_,⟨by omega,by omega,?_,?_,wf,
    ⟨a,b',dv',pref,?_⟩,h.noShared⟩,rfl⟩
  · rw [native_eq nlaws]
    simp [boundNativePush,recognized,sourcePush,decoded,nativePush,referenceNative,
      notFull,finishPush,hwrite,t,b',d,storeLength]
  · simp [published,d,storeLength,h.length]
  · simp [published,d,storeLength,h.capacity,sameCap]
  · intro n
    exact hcap (by omega)


/-- Every fact names its current local and incarnation, as well as its
    initialized extent. A scalar index can survive but does not carry this
    evidence to a different generation or initialized prefix. -/
structure Observation where
  origin : Nat
  ptr : Pointer
  initialized : Nat
  deriving DecidableEq, Repr

def observation (s : Frame) : Observation :=
  ⟨s.origin,s.desc.pointer,s.desc.length⟩

def Current (f : Observation) (s : Frame) : Prop :=
  f = observation s ∧ (s.heap.resolve f.ptr).isSome = true

def IndexCurrent (f : Observation) (index : Nat) (s : Frame) : Prop :=
  Current f s ∧ index < f.initialized

def retired (before after : Frame) : Prop :=
  before.desc.pointer.epoch ≠ after.desc.pointer.epoch ∧
  after.heap.header before.desc.pointer.epoch = none ∧
  after.heap.payload.get before.desc.pointer.epoch = none

theorem retired_no_fact {s t : Frame} (r : retired s t) (f : Observation)
    (old : f.ptr.epoch = s.desc.pointer.epoch) : ¬ Current f t := by
  intro hc
  have hf := hc.2
  simp [Heap.resolve,old,r.2.1] at hf

theorem retired_no_loan {s t : Frame} (r : retired s t) (l : Loan)
    (old : l.ptr = s.desc.pointer.epoch) : t.heap.payload.get l.ptr = none := by
  rw [old,r.2.2]

/-- A genuine full visit has a 32-byte class-1 backing and requests 64
    bytes. The successful path cannot be a keep or in-place remap. -/
theorem run32 {host : Host} (hlaws : HostLaws host)
    {h : Heap} {p : Pointer} {a : Header} {b : Block}
    (ha : h.header p.epoch = some a) (hp : p.address = a.base+16)
    (hb : h.payload.get p.epoch = some b) (hv : a.valid b)
    (size : b.capacity = 32) (choice : Choice) (base : Nat) :
    run good host h p 64 choice base =
      if choice = .refuse then some (.refused h)
      else some (.returned (pooledFinal h p.epoch base 2 b.cells) ⟨base+16,h.payload.next⟩) := by
  rw [host_eq hlaws]
  have cls : classCapacity a.classIndex = 32 := hv.2.2.1.symm.trans size
  have sc : sourceClass 64 = some 2 := by decide
  have cp := full_copy hv.2.2.2.2.2.2
  rw [size] at cp
  by_cases hc : choice = .refuse
  · simp [AllocatorRefinement.run,good,resolve_of ha hp,hb,cls,sc,hc,referenceHost,dedicatedLimit]
  · simp [AllocatorRefinement.run,good,resolve_of ha hp,hb,cls,sc,hc,referenceHost,dedicatedLimit,
      copyEffect,pooledFinal,cp]

/-- The non-null path supplies exactly the preconditions of formal6's
    bound theorem, from the current point invariant and the selected guard.
    Placement is the pre-existing external allocator-host premise. -/
def PlacementAt (s : Frame) (choice : Choice) (base : Nat) : Prop :=
  ∀ a b, s.heap.header s.desc.pointer.epoch = some a →
    s.heap.payload.get s.desc.pointer.epoch = some b →
    HostAddress s.heap s.desc.pointer a b (s.desc.capacity*2*stride) choice base

theorem full_transition {s : Frame} (h : Live s s.counter) (armed : Armed s)
    (guard : s.counter < 6) (full : s.desc.length = s.desc.capacity)
    {runtime : List String} {text : NativeText}
    (decoded : decode runtime = some good) (recognized : nativeRecognized text = true)
    {host : Host} {ops : NativeOps} (hlaws : HostLaws host) (nlaws : NativeLaws ops)
    (choice : Choice) (base : Nat) (place : PlacementAt s choice base) :
    ∃ out, boundNativePush runtime text host ops s.heap s.desc s.counter choice base = some out ∧
      PushLaw s.heap s.desc (ghost s) s.counter [] choice out ∧
      match out with
      | .trapped t d => t = s.heap ∧ d = s.desc ∧ choice = .refuse
      | .pushed t d => Live (published s t d) (s.counter+1) ∧
          retired s (published s t d) ∧ choice ≠ .refuse := by
  have n4 := full_count h guard full
  have len4 : s.desc.length = 4 := h.length.trans n4
  have cap4 : s.desc.capacity = 4 := full.symm.trans len4
  obtain ⟨a,b,dv,he,hcap,wf,gv,ex,hpend⟩ := hypotheses h armed
  have sz : b.capacity = 32 := hcap (by omega)
  have hb := wf.metadata _ _ _ dv.header dv.backing
  have word : s.desc.capacity*2*stride ≤ maxWord := by rw [cap4]; decide
  obtain ⟨out,executed,law⟩ := bound_native_push decoded recognized hlaws nlaws
    wf dv gv ex full (by omega) word hpend choice base
    (place a b dv.header dv.backing)
  have hr := run32 hlaws dv.header dv.pointer dv.backing hb sz choice base
  have bytes : s.desc.capacity*2*stride = 64 := by rw [cap4]; decide
  have schedule :
      boundNativePush runtime text host ops s.heap s.desc s.counter choice base =
      nativePush good host referenceNative s.heap s.desc s.counter choice base := by
    rw [native_eq nlaws]
    simp [boundNativePush,recognized,sourcePush,decoded]
  have fullSchedule :
      nativePush good host referenceNative s.heap s.desc s.counter choice base =
      if choice = .refuse then some (.trapped s.heap s.desc)
      else finishPush referenceNative (pooledFinal s.heap s.desc.pointer.epoch base 2 b.cells)
        ⟨⟨base+16,s.heap.payload.next⟩,4,8⟩ 4 s.counter := by
    simp only [nativePush,referenceNative,len4,cap4]
    have rep : ¬ maxWord < 64 := by decide
    have half : ¬ maxWord / 2 < 4 := by decide
    simp [stride,rep,half,hr,storePointer,storeCapacity]
    split <;> rfl
  by_cases failure : choice = .refuse
  · have eq : out = .trapped s.heap s.desc := by
      rw [schedule,fullSchedule,if_pos failure] at executed
      exact (Option.some.inj executed).symm
    subst out
    exact ⟨_,executed,law,rfl,rfl,failure⟩
  · let mid := pooledFinal s.heap s.desc.pointer.epoch base 2 b.cells
    let q : Pointer := ⟨base+16,s.heap.payload.next⟩
    let a' := newHeader base 2
    let b' : Block := ⟨64,b.cells⟩
    let b'' : Block := ⟨64,b.cells ++ [s.counter]⟩
    let t := mid.setPayload q.epoch b''
    let d : Descriptor := ⟨q,5,8⟩
    have updated : Updated s.heap mid s.desc.pointer.epoch q.epoch a' b' :=
      pooled_updated wf.fresh dv.backing b.cells
    have newId : s.desc.pointer.epoch ≠ q.epoch :=
      Nat.ne_of_lt (live_below wf.fresh dv.backing)
    have blen : b'.cells.length = 4 := by simp [b',he,n4]
    have room : (b'.cells.length+1)*stride ≤ b'.capacity := by rw [blen]; change 5*8 ≤ 64; decide
    have wr := writeEffect_eq (p := q) updated.header rfl updated.payload s.counter room
    rw [blen] at wr
    have fin : finishPush referenceNative mid ⟨q,4,8⟩ 4 s.counter = some (.pushed t d) := by
      simp [finishPush,referenceNative,wr,t,d,b',b'',storeLength]
    have eq : out = .pushed t d := by
      rw [schedule,fullSchedule,if_neg failure] at executed
      change finishPush referenceNative mid ⟨q,4,8⟩ 4 s.counter = some out at executed
      rw [fin] at executed
      exact (Option.some.inj executed).symm
    subst out
    have dv' : DescriptorValid t d a' b'' := by
      refine ⟨updated.header,rfl,?_,?_,by change 5 ≤ 8; decide,by change 8*8 ≤ 64; decide⟩
      · simp [t,d,Heap.setPayload]
      · simp [d,b'',he,n4]
    have liv : Live (published s t d) (s.counter+1) := by
      refine ⟨by omega,by omega,?_,?_,law.1,⟨a',b'',dv',?_,?_⟩,h.noShared⟩
      · change 5 = s.counter+1; omega
      · change 8 = capAt (s.counter+1)
        simp [n4,capAt]
      · simp [b'',he,List.range_succ]
      · omega
    have rt : retired s (published s t d) := by
      refine ⟨newId,updated.retiredHeader newId,?_⟩
      change (mid.payload.put q.epoch (some b'')).get s.desc.pointer.epoch = none
      rw [get_put_other _ _ _ _ newId,updated.retiredPayload newId]
    exact ⟨_,executed,law,liv,rt,failure⟩

/-- Same actual non-null site and exact old extent, but historical P7
    returns the old 32 bytes for a request of 64. No valid modeled append
    exists at the fifth element, even when the real engine returns a value. -/
theorem p7_refuses {s : Frame} (h : Live s s.counter)
    (n4 : s.counter = 4)
    {runtime : List String} {text : NativeText}
    (decoded : decode runtime = some p7) (recognized : nativeRecognized text = true)
    {host : Host} {ops : NativeOps} (nlaws : NativeLaws ops) (choice : Choice) (base : Nat) :
    boundNativePush runtime text host ops s.heap s.desc s.counter choice base = none := by
  obtain ⟨a,b,dv,he,sz⟩ := h.backing
  have size := sz (by omega)
  have len4 : s.desc.length = 4 := h.length.trans n4
  have cap4 : s.desc.capacity = 4 := by simp [h.capacity,n4,capAt]
  have cls : classCapacity a.classIndex = 32 :=
    (h.heap.metadata _ _ _ dv.header dv.backing).2.2.1.symm.trans size
  have hr : run p7 host s.heap s.desc.pointer 64 choice base =
      some (.returned s.heap s.desc.pointer) := by
    simp [AllocatorRefinement.run,p7,resolve_of dv.header dv.pointer,dv.backing,cls,maxWord]
  have bw : b.cells.length = 4 := by simp [he,n4]
  rw [native_eq nlaws]
  have w : writeEffect s.heap s.desc.pointer 32 s.counter = none := by
    simp [writeEffect,resolve_of dv.header dv.pointer,rawAppend,dv.backing,bw,size,stride]
  simp [boundNativePush,recognized,sourcePush,decoded,nativePush,referenceNative,
    len4,cap4,stride,maxWord,hr,finishPush,storePointer,storeCapacity,w]

#print axioms hypotheses
#print axioms room_count
#print axioms full_count
#print axioms run32
#print axioms seed_live
#print axioms seed_effect
#print axioms nonfull
#print axioms full_transition
#print axioms retired_no_fact
#print axioms retired_no_loan
#print axioms p7_refuses
end Vva.VectorPoint
