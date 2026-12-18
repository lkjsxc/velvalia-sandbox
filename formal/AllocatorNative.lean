import AllocatorPhysical
import MovingVecPerm

namespace AllocatorRefinement
open MovingVec

/-- The 24-byte descriptor: payload address at offset 0, length at 8,
    advertised element capacity at 16. The epoch is ghost provenance. -/
structure Descriptor where
  pointer : Pointer
  length : Nat
  capacity : Nat
  deriving DecidableEq, Repr

def Descriptor.words (d : Descriptor) : List Nat :=
  [d.pointer.address, d.length, d.capacity]

structure DescriptorValid (h : Heap) (d : Descriptor) (a : Header) (b : Block) : Prop where
  header : h.header d.pointer.epoch = some a
  pointer : d.pointer.address = a.base + 16
  backing : h.payload.get d.pointer.epoch = some b
  length : d.length = b.cells.length
  lengthBound : d.length ≤ d.capacity
  extent : d.capacity * stride ≤ b.capacity

def writeEffect (h : Heap) (p : Pointer) (offset : Nat) (x : Elem) : Option Heap := do
  let _ ← h.resolve p
  if offset % stride = 0 then
    let m ← rawAppend h.payload p.epoch (offset / stride) x
    pure {h with payload := m}
  else none

/-- Abstract native instruction effects. They are hypotheses, not a proof
    of the emitter, ISA or arbitrary destructor bodies. The native layout
    has stride eight and a nontrivial, total, non-reentrant cleanup; the
    observed drop is its consumed identity and cannot change this heap. -/
structure NativeOps where
  load0 : Descriptor → Pointer
  load8 : Descriptor → Nat
  load16 : Descriptor → Nat
  store0 : Descriptor → Pointer → Descriptor
  store8 : Descriptor → Nat → Descriptor
  store16 : Descriptor → Nat → Descriptor
  copyFromLocal : Heap → Pointer → Nat → Elem → Option Heap
  dropChild : Elem → Option Elem

def storePointer (d : Descriptor) (p : Pointer) : Descriptor := {d with pointer := p}
def storeLength (d : Descriptor) (n : Nat) : Descriptor := {d with length := n}
def storeCapacity (d : Descriptor) (n : Nat) : Descriptor := {d with capacity := n}

structure NativeLaws (ops : NativeOps) : Prop where
  pointerLoad : ops.load0 = Descriptor.pointer
  lengthLoad : ops.load8 = Descriptor.length
  capacityLoad : ops.load16 = Descriptor.capacity
  pointerStore : ops.store0 = storePointer
  lengthStore : ops.store8 = storeLength
  capacityStore : ops.store16 = storeCapacity
  moveRepresentation : ops.copyFromLocal = writeEffect
  atomicDestructor : ops.dropChild = some

def referenceNative : NativeOps :=
  ⟨Descriptor.pointer,Descriptor.length,Descriptor.capacity,
    storePointer,storeLength,storeCapacity,writeEffect,some⟩

theorem referenceNativeLaws : NativeLaws referenceNative :=
  ⟨rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl⟩

theorem native_eq {ops : NativeOps} (laws : NativeLaws ops) : ops = referenceNative := by
  cases ops
  rcases laws with ⟨h1,h2,h3,h4,h5,h6,h7,h8⟩
  simp only at *
  simp [referenceNative,h1,h2,h3,h4,h5,h6,h7,h8]

inductive PushResult where
  | trapped (heap : Heap) (desc : Descriptor)
  | pushed (heap : Heap) (desc : Descriptor)
  deriving DecidableEq, Repr

def finishPush (ops : NativeOps) (h : Heap) (d : Descriptor) (len : Nat)
    (x : Elem) : Option PushResult := do
  let t ← ops.copyFromLocal h (ops.load0 d) (len * stride) x
  pure (.pushed t (ops.store8 d (len + 1)))

/-- Native emitter schedule: capture old length, test full, double capacity
    (zero starts at four), guard both products, call realloc, write pointer
    then capacity, move the argument at old len*stride, write length last.
    The null initial growth is outside this non-null refinement domain. -/
def nativePush (prog : Program) (host : Host) (ops : NativeOps) (h : Heap)
    (d : Descriptor) (x : Elem) (choice : Choice) (base : Nat) : Option PushResult := do
  let len := ops.load8 d
  let cap := ops.load16 d
  if len = cap then
    let start := if cap = 0 then 2 else cap
    if start > maxWord / 2 then pure (.trapped h d)
    else
      let doubled := start * 2
      if doubled * stride > maxWord then pure (.trapped h d)
      else
        match ← run prog host h (ops.load0 d) (doubled * stride) choice base with
        | .refused t => pure (.trapped t d)
        | .returned t q =>
          let updated := ops.store16 (ops.store0 d q) doubled
          finishPush ops t updated len x
  else finishPush ops h d len x

theorem writeEffect_eq {h : Heap} {p : Pointer} {a : Header} {b : Block}
    (ha : h.header p.epoch = some a) (hp : p.address = a.base + 16)
    (hb : h.payload.get p.epoch = some b) (x : Elem)
    (hc : (b.cells.length + 1) * stride ≤ b.capacity) :
    writeEffect h p (b.cells.length * stride) x =
      some (h.setPayload p.epoch {b with cells := b.cells ++ [x]}) := by
  unfold stride at hc
  simp [writeEffect,resolve_of ha hp,rawAppend,hb,hc,stride,Heap.setPayload]

theorem append_wellFormed {h : Heap} {p : Addr} {a : Header} {b : Block}
    (wf : WellFormed h) (ha : h.header p = some a) (hb : h.payload.get p = some b)
    (x : Elem) (hc : (b.cells.length + 1) * stride ≤ b.capacity) :
    WellFormed (h.setPayload p {b with cells := b.cells ++ [x]}) := by
  let b' : Block := {b with cells := b.cells ++ [x]}
  have hv := wf.metadata p a b ha hb
  obtain ⟨h1,h2,h3,h4,h5,h6,_⟩ := hv
  have hv' : a.valid b' := ⟨h1,h2,h3,h4,h5,h6,by simpa [b',Block.sized] using hc⟩
  have u : Updated h (h.setPayload p b') p p a b' := by
    refine ⟨fresh_put wf.fresh (live_below wf.fresh hb) _,ha,?_,?_,?_,?_,?_⟩
    · simp [Heap.setPayload]
    · intro hn; contradiction
    · intro hn; contradiction
    · intro _ _ _; rfl
    · intro r hr _; exact get_put_other _ _ _ _ hr
  apply updated_wellFormed wf u hv'
  intro r c d hr hd hn
  exact wf.disjoint p r a b c d (Ne.symm hn) ha hb hr hd

/-- Successful full push refines reserve with the *actual* doubled request,
    then slice 5's appendInput (rather than its hypothetical fallible push).
    Terminal failure has no ghost cleanup or descriptor publication. -/
def PushLaw (h : Heap) (d : Descriptor) (g : Ghost) (x : Elem)
    (rest : List Elem) (choice : Choice) : PushResult → Prop
  | .trapped t e => t = h ∧ e = d
  | .pushed t e =>
    WellFormed t ∧ (∃ a b, DescriptorValid t e a b) ∧
    e.length = d.length + 1 ∧ e.capacity = d.capacity * 2 ∧
    (∃ intermediate final : State,
      reserve ⟨h.payload,g⟩ d.pointer.epoch (d.capacity * 2 * stride) choice =
        some (intermediate,true) ∧
      appendInput intermediate x rest = some final ∧
      final.raw = t.payload ∧ final.ghost.owner = some e.pointer.epoch ∧
      Valid final ∧ final.ghost.cells = g.cells ++ [x] ∧
      final.ghost.pending = rest ∧ final.ghost.dropped = g.dropped ∧
      final.ghost.inventory = g.inventory)

theorem native_full_push {host : Host} {ops : NativeOps}
    (hlaws : HostLaws host) (nlaws : NativeLaws ops)
    {h : Heap} {d : Descriptor} {a : Header} {old : Block} {g : Ghost}
    (wf : WellFormed h) (dv : DescriptorValid h d a old)
    (gv : Valid ⟨h.payload,g⟩) (ex : Exclusive g d.pointer.epoch)
    (full : d.length = d.capacity) (positive : 0 < d.capacity)
    (word : d.capacity * 2 * stride ≤ maxWord)
    {x : Elem} {rest : List Elem} (pending : g.pending = x :: rest)
    (choice : Choice) (base : Nat)
    (place : HostAddress h d.pointer a old (d.capacity * 2 * stride) choice base) :
    ∃ out, nativePush good host ops h d x choice base = some out ∧
      PushLaw h d g x rest choice out := by
  rw [native_eq nlaws]
  have hnonzero : d.capacity ≠ 0 := Nat.ne_of_gt positive
  have hdouble : ¬ maxWord / 2 < d.capacity := by
    unfold stride at word
    omega
  have hword : ¬ maxWord < d.capacity * 2 * stride := Nat.not_lt_of_ge word
  have hb := gv.backing.2
  change (match g.owner with | none => g.cells = [] | some p => _) at hb
  rw [ex.1] at hb
  obtain ⟨b0,hb0,he0,_⟩ := hb
  rw [dv.backing] at hb0
  cases hb0
  obtain ⟨out,hr,hab,hcontract,hphys⟩ :=
    refinement hlaws wf dv.header dv.pointer dv.backing _ choice base place
  cases out with
  | refused t =>
    have ht : t = h := hphys
    subst t
    exact ⟨.trapped h d,by simp [nativePush,referenceNative,full,hnonzero,hdouble,hword,hr],rfl,rfl⟩
  | returned t q =>
    obtain ⟨⟨b,hb,hcap,hcells,hsz⟩,hret,hframe,hfreshid,hfresh⟩ := hcontract
    obtain ⟨wft,⟨a',ha',hp'⟩,_,_⟩ := hphys
    have hlen : d.length = b.cells.length := by rw [hcells]; exact dv.length
    have hroom : (b.cells.length + 1) * stride ≤ b.capacity := by
      unfold stride at *
      omega
    let b' : Block := {b with cells := b.cells ++ [x]}
    let t' := t.setPayload q.epoch b'
    let d' : Descriptor := ⟨q,d.length + 1,d.capacity * 2⟩
    have wft' : WellFormed t' := append_wellFormed wft ha' hb x hroom
    have dv' : DescriptorValid t' d' a' b' := by
      refine ⟨ha',hp',?_,?_,?_,hcap⟩
      · simp [t',Heap.setPayload,d']
      · simp [d',b',hlen]
      · simp [d']; omega
    let s : State := ⟨h.payload,g⟩
    let mid : State := ⟨t.payload,{g with owner := some q.epoch}⟩
    let final : State := ⟨t'.payload,{mid.ghost with cells := g.cells ++ [x], pending := rest}⟩
    have hreserve : reserve s d.pointer.epoch (d.capacity * 2 * stride) choice =
        some (mid,true) := by
      simp [s,mid,reserve,hab,Result.project]
    have hrspec : ReserveSpec s (d.capacity * 2 * stride) mid true := by
      refine .returned _ _ b hb hcap (hcells.trans he0) hsz hfresh ?_ ?_ ?_
      · simpa [s,ex.1] using hret
      · simpa [s,ex.1] using hframe
      · simpa [s,ex.1] using hfreshid
    obtain ⟨vmid,hinventory,hdrops⟩ := reserve_preserves gv ex.2 hrspec
    have hroom' : (mid.ghost.cells.length + 1) * stride ≤ b.capacity := by
      change (g.cells.length + 1) * stride ≤ b.capacity
      rw [← he0,← hcells]
      exact hroom
    have happend : appendInput mid x rest = some final := by
      simp [appendInput,mid,final,rawAppend,hb,hcells,he0,hroom',t',b',Heap.setPayload]
    obtain ⟨f,hf,vf,hi,hc,hd,hp⟩ :=
      append_safe vmid (p := q.epoch) rfl ex.2 hb (hcells.trans he0) hroom' pending
    rw [happend] at hf
    cases hf
    refine ⟨.pushed t' d',?_,wft',⟨a',b',dv'⟩,rfl,rfl,mid,final,
      hreserve,happend,rfl,rfl,vf,rfl,rfl,rfl,hi.symm.trans hinventory.symm⟩
    have hwrite := writeEffect_eq ha' hp' hb x hroom
    rw [← hlen] at hwrite
    rw [full] at hwrite
    simp [nativePush,referenceNative,full,hnonzero,hdouble,hword,hr,
      storePointer,storeCapacity,finishPush,storeLength,hwrite,t',b',d']

/-- Exactly the emitter's increasing-index cleanup loop. The native
    destructor hypothesis is atomic and produces its observed identity. -/
def collect (ops : NativeOps) (m : Mem) (p i : Nat) : Nat → Option (List Elem)
  | 0 => some []
  | n + 1 => do
    let x ← rawRead m p i
    let event ← ops.dropChild x
    let tail ← collect ops m p (i + 1) n
    pure (event :: tail)

theorem collect_eq {m : Mem} {p : Addr} {b : Block}
    (hb : m.get p = some b) (hw : b.sized) (i n : Nat)
    (bound : i + n ≤ b.cells.length) :
    collect referenceNative m p i n = some ((b.cells.drop i).take n) := by
  induction n generalizing i with
  | zero => simp [collect]
  | succ n ih =>
    have hi : i < b.cells.length := by omega
    have hc : (i + 1) * stride ≤ b.capacity := by
      unfold Block.sized stride at *
      omega
    have hr := ih (i + 1) (by omega)
    rw [List.drop_eq_getElem_cons hi, List.take_succ_cons]
    simp [collect,rawRead,hb,hc,List.getElem?_eq_getElem hi,show referenceNative.dropChild = some from rfl,hr]

def nativeCleanup (host : Host) (ops : NativeOps) (h : Heap)
    (d : Descriptor) : Option (Heap × List Elem) := do
  let p := ops.load0 d
  let _ ← h.resolve p
  let events ← collect ops h.payload p.epoch 0 (ops.load8 d)
  pure (host.release h p.epoch,events)

@[simp] theorem payload_retire (h : Heap) (p : Addr) :
    (h.retire p).payload = h.payload.put p none := rfl

theorem retire_wellFormed {h : Heap} {p : Addr} {old : Block}
    (wf : WellFormed h) (ho : h.payload.get p = some old) :
    WellFormed (h.retire p) := by
  constructor
  · exact fresh_put wf.fresh (live_below wf.fresh ho) _
  · intro r
    by_cases hr : r = p
    · subst r; simp
    · simp [header_retire_other _ _ _ hr,get_put_other _ _ _ _ hr]
      exact wf.live r
  · intro r a b ha hb
    by_cases hr : r = p
    · subst r; simp at ha
    · simp [header_retire_other _ _ _ hr] at ha
      simp [get_put_other _ _ _ _ hr] at hb
      exact wf.metadata r a b ha hb
  · intro r s a b c d hrs ha hb hc hd
    by_cases hr : r = p
    · subst r; simp at ha
    · by_cases hs : s = p
      · subst s; simp at hc
      · simp [header_retire_other _ _ _ hr] at ha
        simp [get_put_other _ _ _ _ hr] at hb
        simp [header_retire_other _ _ _ hs] at hc
        simp [get_put_other _ _ _ _ hs] at hd
        exact wf.disjoint r s a b c d hrs ha hb hc hd

/-- Cleanup reads the descriptor's old length, drops exactly the ordered
    initialized prefix, then releases the physical backing. No drop on an
    allocator trap is claimed. Release success is a host/callee hypothesis. -/
theorem native_cleanup_sound {host : Host} {ops : NativeOps}
    (hlaws : HostLaws host) (nlaws : NativeLaws ops)
    {h : Heap} {d : Descriptor} {a : Header} {b : Block} {g : Ghost}
    (wf : WellFormed h) (dv : DescriptorValid h d a b)
    (gv : Valid ⟨h.payload,g⟩) (ex : Exclusive g d.pointer.epoch) :
    ∃ t final, nativeCleanup host ops h d = some (t,g.cells) ∧
      execute ⟨h.payload,g⟩ (.destroy d.pointer.epoch) = some (final,.destroyed g.cells) ∧
      t.payload = final.raw ∧ WellFormed t ∧ t.header d.pointer.epoch = none ∧
      Valid final ∧ final.ghost.owner = none ∧ final.ghost.dropped = g.dropped ++ g.cells := by
  rw [host_eq hlaws,native_eq nlaws]
  have hb := gv.backing.2
  change (match g.owner with | none => g.cells = [] | some p => _) at hb
  rw [ex.1] at hb
  obtain ⟨b0,hb0,he0,_⟩ := hb
  rw [dv.backing] at hb0
  cases hb0
  have hw := (wf.metadata _ _ _ dv.header dv.backing).2.2.2.2.2.2
  have hcollect := collect_eq dv.backing hw 0 d.length (by rw [dv.length]; omega)
  simp [dv.length,he0] at hcollect
  have hlen : d.length = g.cells.length := dv.length.trans (congrArg List.length he0)
  let t := h.retire d.pointer.epoch
  obtain ⟨final,hfinal,vfinal,_,howner,_,hdrops⟩ := destroy_safe gv ex.1 ex.2
  refine ⟨t,final,?_,hfinal,?_,retire_wellFormed wf dv.backing,header_retire_same _ _,vfinal,howner,hdrops⟩
  · simp [nativeCleanup,show referenceNative.load0 = Descriptor.pointer from rfl,
      show referenceNative.load8 = Descriptor.length from rfl,referenceHost,resolve_of dv.header dv.pointer,hlen,hcollect,t]
  · simp [execute,dv.backing,rawFree,he0] at hfinal
    cases hfinal
    rfl

/-- Reuse is physical, not logical: release then allocation may select
    the identical numeric base. The old token stays invalid and the new
    token has the fresh epoch. No claim of a guaranteed host reuse policy. -/
theorem reused_address {h : Heap} {p : Pointer} {a : Header} {old : Block}
    (wf : WellFormed h) (ha : h.header p.epoch = some a)
    (hp : p.address = a.base + 16) (ho : h.payload.get p.epoch = some old) :
    let t := allocEffect (h.retire p.epoch) a.base a.classIndex
    let q := a.pointer h.payload.next
    old.capacity = classCapacity a.classIndex ∧ p.address = q.address ∧ p.epoch ≠ q.epoch ∧
      t.resolve p = none ∧ t.resolve q = some (newHeader a.base a.classIndex) ∧
      t.payload.get p.epoch = none ∧
      t.payload.get q.epoch = some ⟨classCapacity a.classIndex,[]⟩ := by
  have hn : p.epoch ≠ h.payload.next := Nat.ne_of_lt (live_below wf.fresh ho)
  have hnext : (h.retire p.epoch).payload.next = h.payload.next := rfl
  refine ⟨(wf.metadata _ _ _ ha ho).2.2.1,hp,hn,?_,?_,?_,?_⟩
  · simp [Heap.resolve,allocEffect,header_alloc_other _ _ _ _ (by rw [hnext]; exact hn)]
  · have hnew := header_alloc_same (h.retire p.epoch) (newHeader a.base a.classIndex) (Block.mk (classCapacity a.classIndex) [])
    rw [hnext] at hnew
    change ((h.retire p.epoch).alloc (newHeader a.base a.classIndex) ⟨classCapacity a.classIndex,[]⟩).resolve ⟨a.base + 16,h.payload.next⟩ = some (newHeader a.base a.classIndex)
    unfold Heap.resolve
    simp only
    rw [hnew]
    simp [newHeader]
  · change ((h.retire p.epoch).payload.alloc ⟨classCapacity a.classIndex,[]⟩).get p.epoch = none
    rw [get_alloc_other _ _ _ (by rw [hnext]; exact hn),payload_retire,get_put_same]
  · exact get_alloc _ _

end AllocatorRefinement
