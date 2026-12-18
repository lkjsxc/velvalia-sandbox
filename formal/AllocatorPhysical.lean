import AllocatorRefinement

namespace AllocatorRefinement
open MovingVec

@[simp] theorem header_setPayload (h : Heap) (p q : Addr) (b : Block) :
    (h.setPayload p b).header q = h.header q := rfl

@[simp] theorem payload_setHeader (h : Heap) (p : Addr) (a : Option Header) :
    (h.setHeader p a).payload = h.payload := rfl

@[simp] theorem header_alloc_same (h : Heap) (a : Header) (b : Block) :
    (h.alloc a b).header h.payload.next = some a := by
  exact header_set_same _ _ _

theorem header_alloc_other (h : Heap) (a : Header) (b : Block) (q : Addr)
    (hn : q ≠ h.payload.next) : (h.alloc a b).header q = h.header q :=
  header_set_other _ _ _ _ hn

@[simp] theorem header_retire_same (h : Heap) (p : Addr) :
    (h.retire p).header p = none := header_set_same _ _ _

theorem header_retire_other (h : Heap) (p q : Addr) (hn : q ≠ p) :
    (h.retire p).header q = h.header q := header_set_other _ _ _ _ hn

theorem header_changeClass {h : Heap} {p : Addr} {a : Header} (k : Nat)
    (ha : h.header p = some a) :
    h.changeClass p k = h.setHeader p (some {a with classIndex := k}) := by
  simp [Heap.changeClass, ha]

theorem no_header_above {h : Heap} (wf : WellFormed h) {p : Addr}
    (hf : h.payload.next ≤ p) : h.header p = none := by
  have he := wf.live p
  rw [wf.fresh p hf] at he
  cases hh : h.header p <;> simp_all

theorem physical_offsets {a : Header} {b : Block} {p : Pointer}
    (hv : a.valid b) (hp : p.address = a.base + 16) :
    p.address - 16 = a.base ∧ a.base + 8 < p.address ∧
    p.address + b.capacity ≤ maxWord ∧ 0 < p.address := by
  obtain ⟨_,_,_,hb,_,he,_⟩ := hv
  refine ⟨?_,?_,?_,?_⟩ <;> omega

theorem word_header_shift {a : Header} {b : Block} (hv : a.valid b) :
    (16 <<< a.classIndex) % (maxWord + 1) = b.capacity ∧ a.classIndex < 64 := by
  obtain ⟨hk,_,hs,_,_,he,_⟩ := hv
  refine ⟨?_,by omega⟩
  rw [Nat.shiftLeft_eq,show 16 * 2 ^ a.classIndex = b.capacity from hs.symm]
  exact Nat.mod_eq_of_lt (by omega)

/-- Distinct live epochs cannot name the same numeric payload address. This
    does not validate a stale epoch when the numeric address is reused. -/
theorem live_address_unique {h : Heap} (wf : WellFormed h)
    {p q : Addr} {a c : Header} {b d : Block}
    (ha : h.header p = some a) (hb : h.payload.get p = some b)
    (hc : h.header q = some c) (hd : h.payload.get q = some d)
    (same : a.base + 16 = c.base + 16) : p = q := by
  by_cases hn : p = q
  · exact hn
  · rcases wf.disjoint p q a b c d hn ha hb hc hd with hsep | hsep <;> omega

theorem separated_symm {a c : Header} {b d : Block} :
    separated a b c d → separated c d a b := by
  unfold separated; exact Or.symm

/-- Placement for the exact branch taken. The real Linux host may fail,
    may extend in place, or may return a different base. In-place placement
    excludes its own old block; a moved placement excludes it only for
    dedicated remap (pooled allocate runs before release). No placement
    assumption is required when allocation is not attempted or fails. -/
def HostAddress (h : Heap) (p : Pointer) (a : Header) (old : Block)
    (bytes : Nat) (choice : Choice) (base : Nat) : Prop :=
  ∀ k, sourceClass bytes = some k → old.capacity < bytes → choice ≠ .refuse →
    if dedicatedLimit < old.capacity ∧ choice = .inPlace then
      Placement h p.epoch a.base (classCapacity k) true
    else
      Placement h p.epoch base (classCapacity k) (decide (dedicatedLimit < old.capacity)) ∧
      base ≠ a.base

/-- Pointwise effect of a successful source operation. It does not prescribe
    shadow-map history or assume that a numeric address is never reused. -/
structure Updated (h t : Heap) (p q : Addr) (a : Header) (b : Block) : Prop where
  fresh : Fresh t.payload
  header : t.header q = some a
  payload : t.payload.get q = some b
  retiredHeader : p ≠ q → t.header p = none
  retiredPayload : p ≠ q → t.payload.get p = none
  frameHeader : ∀ r, r ≠ q → r ≠ p → t.header r = h.header r
  framePayload : ∀ r, r ≠ q → r ≠ p → t.payload.get r = h.payload.get r

theorem Updated.other {h t : Heap} {p q : Addr} {a c : Header} {b d : Block}
    (u : Updated h t p q a b) {r : Addr} (hr : r ≠ q)
    (hc : t.header r = some c) (hd : t.payload.get r = some d) :
    r ≠ p ∧ h.header r = some c ∧ h.payload.get r = some d := by
  have hp : r ≠ p := by
    intro he; subst r
    rw [u.retiredHeader hr] at hc
    contradiction
  exact ⟨hp, (u.frameHeader r hr hp).symm.trans hc,
    (u.framePayload r hr hp).symm.trans hd⟩

theorem updated_wellFormed {h t : Heap} {p q : Addr} {a : Header} {b : Block}
    (wf : WellFormed h) (u : Updated h t p q a b)
    (hv : a.valid b)
    (space : ∀ r c d, h.header r = some c → h.payload.get r = some d →
      r ≠ p → separated a b c d) :
    WellFormed t := by
  constructor
  · exact u.fresh
  · intro r
    by_cases hr : r = q
    · subst r; simp [u.header,u.payload]
    · by_cases hp : r = p
      · subst r; simp [u.retiredHeader hr,u.retiredPayload hr]
      · rw [u.frameHeader r hr hp,u.framePayload r hr hp]
        exact wf.live r
  · intro r c d hc hd
    by_cases hr : r = q
    · subst r; rw [u.header] at hc; rw [u.payload] at hd
      cases hc; cases hd; exact hv
    · obtain ⟨_,hc',hd'⟩ := u.other hr hc hd
      exact wf.metadata r c d hc' hd'
  · intro r s c d e f hrs hc hd he hf
    by_cases hr : r = q
    · subst r
      rw [u.header] at hc; rw [u.payload] at hd
      cases hc; cases hd
      obtain ⟨hs,he',hf'⟩ := u.other (Ne.symm hrs) he hf
      exact space s e f he' hf' hs
    · by_cases hs : s = q
      · subst s
        rw [u.header] at he; rw [u.payload] at hf
        cases he; cases hf
        obtain ⟨hr',hc',hd'⟩ := u.other hr hc hd
        exact separated_symm (space r c d hc' hd' hr')
      · obtain ⟨_,hc',hd'⟩ := u.other hr hc hd
        obtain ⟨_,he',hf'⟩ := u.other hs he hf
        exact wf.disjoint r s c d e f hrs hc' hd' he' hf'

theorem placement_valid {h : Heap} {p base k bytes : Nat} {xs : List Elem}
    {excludeOld : Bool}
    (hc : sourceClass bytes = some k)
    (hw : xs.length * stride ≤ classCapacity k)
    (place : Placement h p base (classCapacity k) excludeOld) :
    (newHeader base k).valid ⟨classCapacity k,xs⟩ := by
  exact ⟨sourceClass_bound hc,rfl,rfl,place.1,place.2.1,place.2.2.1,hw⟩

theorem placement_frame {h : Heap} {p base k : Nat} {xs : List Elem}
    {excludeOld : Bool}
    (place : Placement h p base (classCapacity k) excludeOld) :
    ∀ r c d, h.header r = some c → h.payload.get r = some d →
      r ≠ p → separated (newHeader base k) ⟨classCapacity k,xs⟩ c d := by
  intro r c d hc hd hr
  exact place.2.2.2 r c d hc hd (Or.inr hr)

def pooledFinal (h : Heap) (p base k : Nat) (xs : List Elem) : Heap :=
  ((allocEffect h base k).setPayload h.payload.next ⟨classCapacity k,xs⟩).retire p

def movingFinal (h : Heap) (p : Addr) (a : Header) (base k : Nat) (xs : List Elem) : Heap :=
  ((h.alloc {a with base := base} ⟨classCapacity k,xs⟩).retire p).setHeader
    h.payload.next (some {a with base := base, classIndex := k})

def inPlaceFinal (h : Heap) (p : Addr) (a : Header) (k : Nat) (xs : List Elem) : Heap :=
  (h.setPayload p ⟨classCapacity k,xs⟩).setHeader p (some {a with classIndex := k})

theorem pooled_updated {h : Heap} {p base k : Nat} {old : Block}
    (hf : Fresh h.payload) (ho : h.payload.get p = some old) (xs : List Elem) :
    Updated h (pooledFinal h p base k xs) p h.payload.next
      (newHeader base k) ⟨classCapacity k,xs⟩ := by
  have hp := live_below hf ho
  have hn : h.payload.next ≠ p := Nat.ne_of_gt hp
  have hp' : p ≠ h.payload.next := Ne.symm hn
  have hf' := fresh_alloc h.payload hf (Block.mk (classCapacity k) [])
  have hf'' := fresh_put hf' (p := h.payload.next) (by simp [Mem.alloc, Mem.put]) (some ⟨classCapacity k,xs⟩)
  refine ⟨?_,?_,?_,?_,?_,?_,?_⟩
  · exact fresh_put hf'' (Nat.lt_succ_of_lt hp) none
  · simp [pooledFinal, allocEffect, header_retire_other _ _ _ hn]
  · simp [pooledFinal, allocEffect, Heap.retire, Heap.setPayload, Heap.alloc,
      get_put_other _ _ _ _ hn]
  · intro _; simp [pooledFinal]
  · intro _; simp [pooledFinal, Heap.retire]
  · intro r hr hs
    simp [pooledFinal, allocEffect, header_retire_other _ _ _ hs, header_alloc_other _ _ _ _ hr]
  · intro r hr hs
    simp [pooledFinal, allocEffect, Heap.retire, Heap.setPayload, Heap.alloc,
      get_put_other _ _ _ _ hs, get_put_other _ _ _ _ hr, get_alloc_other _ _ _ hr]

theorem moving_updated {h : Heap} {p base k : Nat} {a : Header} {old : Block}
    (hf : Fresh h.payload) (ho : h.payload.get p = some old) (xs : List Elem) :
    Updated h (movingFinal h p a base k xs) p h.payload.next
      {a with base := base, classIndex := k} ⟨classCapacity k,xs⟩ := by
  have hp := live_below hf ho
  have hn : h.payload.next ≠ p := Nat.ne_of_gt hp
  have hp' : p ≠ h.payload.next := Ne.symm hn
  refine ⟨?_,?_,?_,?_,?_,?_,?_⟩
  · exact fresh_put (fresh_alloc h.payload hf _) (Nat.lt_succ_of_lt hp) none
  · simp [movingFinal]
  · simp [movingFinal, Heap.retire, Heap.alloc, get_put_other _ _ _ _ hn]
  · intro _; simp [movingFinal, header_set_other _ _ _ _ hp']
  · intro _; simp [movingFinal, Heap.retire]
  · intro r hr hs
    simp [movingFinal, header_set_other _ _ _ _ hr,
      header_retire_other _ _ _ hs, header_alloc_other _ _ _ _ hr]
  · intro r hr hs
    simp [movingFinal, Heap.retire, Heap.alloc, get_put_other _ _ _ _ hs,
      get_alloc_other _ _ _ hr]

theorem inPlace_updated {h : Heap} {p k : Nat} {a : Header} {old : Block}
    (hf : Fresh h.payload) (ho : h.payload.get p = some old) (xs : List Elem) :
    Updated h (inPlaceFinal h p a k xs) p p
      {a with classIndex := k} ⟨classCapacity k,xs⟩ := by
  refine ⟨?_,?_,?_,?_,?_,?_,?_⟩
  · exact fresh_put hf (live_below hf ho) _
  · simp [inPlaceFinal]
  · simp [inPlaceFinal, Heap.setPayload]
  · intro hn; contradiction
  · intro hn; contradiction
  · intro r hr _; simp [inPlaceFinal, header_set_other _ _ _ _ hr]
  · intro r hr _; simp [inPlaceFinal, Heap.setPayload, get_put_other _ _ _ _ hr]

/-- Header and provenance laws in addition to slice 5's block contract.
    Exact terminal failure preserves live metadata as well as payload.
    A successful move retires its old header and a moved token must name
    a different physical address; all unrelated headers are framed. -/
def PhysicalLaw (h : Heap) (p : Pointer) : Result → Prop
  | .refused t => t = h
  | .returned t q =>
    WellFormed t ∧ (∃ a, t.header q.epoch = some a ∧ q.address = a.base + 16) ∧
    (p.epoch ≠ q.epoch → t.header p.epoch = none ∧ p.address ≠ q.address) ∧
    (∀ r, r ≠ q.epoch → r ≠ p.epoch → t.header r = h.header r)

theorem updated_physical {h t : Heap} {p q : Pointer} {a : Header} {b : Block}
    (wf : WellFormed t) (u : Updated h t p.epoch q.epoch a b)
    (hq : q.address = a.base + 16)
    (different : p.epoch ≠ q.epoch → p.address ≠ q.address) :
    PhysicalLaw h p (.returned t q) :=
  ⟨wf,⟨a,u.header,hq⟩,fun hn => ⟨u.retiredHeader hn,different hn⟩,u.frameHeader⟩

theorem keep_physical {h : Heap} {p : Pointer} {a : Header}
    (wf : WellFormed h) (ha : h.header p.epoch = some a) (hp : p.address = a.base + 16) :
    PhysicalLaw h p (.returned h p) := by
  exact ⟨wf,⟨a,ha,hp⟩,fun hn => False.elim (hn rfl),fun _ _ _ => rfl⟩

theorem run_physical {host : Host} (laws : HostLaws host)
    {h : Heap} {p : Pointer} {a : Header} {old : Block} (wf : WellFormed h)
    (ha : h.header p.epoch = some a) (hp : p.address = a.base + 16)
    (ho : h.payload.get p.epoch = some old) (bytes : Nat) (choice : Choice) (base : Nat)
    (place : HostAddress h p a old bytes choice base) :
    ∃ out, run good host h p bytes choice base = some out ∧ PhysicalLaw h p out := by
  rw [host_eq laws]
  have hr := resolve_of ha hp
  have hv := wf.metadata p.epoch a old ha ho
  obtain ⟨_,hlink,hs,_,_,_,hw⟩ := hv
  have hnew : h.payload.next ≠ p.epoch := Nat.ne_of_gt (live_below wf.fresh ho)
  by_cases hk : bytes ≤ old.capacity
  · exact ⟨_,by simp [run,good,hr,ho,← hs,hk],keep_physical wf ha hp⟩
  · cases hc : sourceClass bytes with
    | none =>
      exact ⟨.refused h,by simp [run,good,hr,ho,← hs,hk,hc,referenceHost],rfl⟩
    | some k =>
      have hg : old.capacity ≤ classCapacity k := by
        have := (sourceClass_capacity hc).1
        omega
      have hsized : old.cells.length * stride ≤ classCapacity k := Nat.le_trans hw hg
      by_cases hch : choice = .refuse
      · exact ⟨.refused h,by simp [run,good,hr,ho,← hs,hk,hc,hch,referenceHost],rfl⟩
      · have pl := place k hc (by omega) hch
        by_cases hd : dedicatedLimit < old.capacity
        · by_cases hi : choice = .inPlace
          · simp [hd,hi] at pl
            have he : {a with classIndex := k} = newHeader a.base k := by
              cases a; simp [newHeader] at *; exact hlink
            let t := inPlaceFinal h p.epoch a k old.cells
            let q := a.pointer p.epoch
            have u := inPlace_updated (a := a) (k := k) wf.fresh ho old.cells
            have wft : WellFormed t := updated_wellFormed wf u
              (he ▸ placement_valid hc hsized pl) (he ▸ placement_frame (xs := old.cells) pl)
            refine ⟨.returned t q,?_,updated_physical wft u rfl (fun hn => False.elim (hn rfl))⟩
            simp [run,good,hr,ho,← hs,hk,hc,hch,hd,hi,referenceHost,remapEffect,
              t,q,Header.pointer,inPlaceFinal,header_changeClass k (show (h.setPayload p.epoch ⟨classCapacity k,old.cells⟩).header p.epoch = some a by simpa using ha)]
          · simp [hd,hi] at pl
            have he : {a with base := base, classIndex := k} = newHeader base k := by
              cases a; simp [newHeader] at *; exact hlink
            let t := movingFinal h p.epoch a base k old.cells
            let q : Pointer := ⟨base + 16,h.payload.next⟩
            have u := moving_updated (a := a) (k := k) (base := base) wf.fresh ho old.cells
            have wft : WellFormed t := updated_wellFormed wf u
              (he ▸ placement_valid hc hsized pl.1) (he ▸ placement_frame (xs := old.cells) pl.1)
            refine ⟨.returned t q,?_,updated_physical wft u rfl (fun _ hn => pl.2 (by simp [q,hp] at hn; exact hn.symm))⟩
            have hm : ((h.alloc {a with base := base} ⟨classCapacity k,old.cells⟩).retire p.epoch).header h.payload.next =
                some {a with base := base} := by
              rw [header_retire_other _ _ _ hnew,header_alloc_same]
            simp [run,good,hr,ho,← hs,hk,hc,hch,hd,hi,referenceHost,remapEffect,
              t,q,movingFinal,header_changeClass k hm]
        · simp [hd] at pl
          let t := pooledFinal h p.epoch base k old.cells
          let q : Pointer := ⟨base + 16,h.payload.next⟩
          have u := pooled_updated (k := k) (base := base) wf.fresh ho old.cells
          have wft : WellFormed t := updated_wellFormed wf u
            (placement_valid hc hsized pl.1) (placement_frame (xs := old.cells) pl.1)
          refine ⟨.returned t q,?_,updated_physical wft u rfl (fun _ hn => pl.2 (by simp [q,hp] at hn; exact hn.symm))⟩
          simp [run,good,hr,ho,← hs,hk,hc,hch,hd,referenceHost,copyEffect,
            full_copy hw,t,q,pooledFinal]

/-- Public refinement: the concrete source schedule reaches an outcome;
    its projection is the existing slice-5 executable result and satisfies
    its independent universal contract, plus the physical metadata laws. -/
theorem refinement {host : Host} (laws : HostLaws host)
    {h : Heap} {p : Pointer} {a : Header} {old : Block} (wf : WellFormed h)
    (ha : h.header p.epoch = some a) (hp : p.address = a.base + 16)
    (ho : h.payload.get p.epoch = some old) (bytes : Nat) (choice : Choice) (base : Nat)
    (place : HostAddress h p a old bytes choice base) :
    ∃ out, run good host h p bytes choice base = some out ∧
      reallocate .good h.payload (some p.epoch) bytes choice = some out.project ∧
      Contract h.payload (some p.epoch) old.cells bytes out.project ∧
      PhysicalLaw h p out := by
  obtain ⟨out,hr,hphys⟩ := run_physical laws wf ha hp ho bytes choice base place
  have hv := wf.metadata p.epoch a old ha ho
  have he := run_project laws wf.fresh ha hp ho hv bytes choice base
  rw [hr] at he
  have hi : Input h.payload (some p.epoch) old.cells := ⟨wf.fresh,old,ho,rfl,hv.2.2.2.2.2.2⟩
  obtain ⟨abstract,hab,hcontract⟩ := good_reallocate hi bytes choice
  have he' : abstract = out.project := Option.some.inj (hab.symm.trans he.symm)
  exact ⟨out,hr,he.symm,he' ▸ hcontract,hphys⟩

end AllocatorRefinement
