import MovingVec

/-!
Non-null runtime reallocate, at the projected native memory boundary.
Payload capacity and class metadata are separate; epochs are ghost identities,
not extra machine words. A physical address is never itself an ownership token.
-/
namespace AllocatorRefinement
open MovingVec

def classCapacity (k : Nat) : Nat := 16 * 2 ^ k

def classLoop : Nat → Nat → Nat → Option Nat
  | 0, bytes, k =>
    if bytes ≤ classCapacity k ∧ classCapacity k + 16 ≤ maxWord then some k else none
  | fuel + 1, bytes, k =>
    if bytes ≤ classCapacity k then
      if classCapacity k + 16 ≤ maxWord then some k else none
    else if classCapacity k ≤ maxWord / 2 then classLoop fuel bytes (k + 1)
    else none

def sourceClass (bytes : Nat) : Option Nat := classLoop 59 bytes 0

theorem classCapacity_succ (k : Nat) : classCapacity (k + 1) = classCapacity k * 2 := by
  simp [classCapacity, Nat.pow_succ, Nat.mul_assoc]

theorem classLoop_refines (fuel bytes k : Nat) :
    (classLoop fuel bytes k).map classCapacity = roundClass fuel bytes (classCapacity k) := by
  induction fuel generalizing k with
  | zero => simp only [classLoop, roundClass]; split <;> simp_all
  | succ fuel ih =>
    simp only [classLoop, roundClass]
    split
    · split <;> simp_all
    · split
      · rw [ih, classCapacity_succ]
      · rfl

theorem sourceClass_refines (bytes : Nat) :
    (sourceClass bytes).map classCapacity = payloadCapacity bytes := by
  exact classLoop_refines 59 bytes 0

theorem classLoop_bound (fuel bytes k c : Nat) (h : classLoop fuel bytes k = some c) :
    k ≤ c ∧ c ≤ k + fuel := by
  induction fuel generalizing k with
  | zero =>
    simp only [classLoop] at h
    split at h
    · cases h; constructor <;> omega
    · contradiction
  | succ fuel ih =>
    simp only [classLoop] at h
    split at h
    · split at h
      · cases h; constructor <;> omega
      · contradiction
    · split at h
      · obtain ⟨h1,h2⟩ := ih (k + 1) h; constructor <;> omega
      · contradiction

theorem sourceClass_bound {bytes k : Nat} (h : sourceClass bytes = some k) : k ≤ 59 :=
  (classLoop_bound 59 bytes 0 k h).2

theorem sourceClass_capacity {bytes k : Nat} (h : sourceClass bytes = some k) :
    bytes ≤ classCapacity k ∧ classCapacity k + 16 ≤ maxWord := by
  apply capacity_sound
  rw [← sourceClass_refines, h]; rfl

structure Header where
  base : Nat          -- address of the class word, not the payload
  classIndex : Nat         -- raw_load64(base)
  nextFree : Nat      -- raw_load64(base + 8); zero while live
  deriving DecidableEq, Repr

structure Pointer where
  address : Nat       -- physical payload address = base + 16
  epoch : Addr        -- proof-only allocation incarnation
  deriving DecidableEq, Repr

def Header.pointer (h : Header) (epoch : Addr) : Pointer := ⟨h.base + 16, epoch⟩

def Header.valid (h : Header) (b : Block) : Prop :=
  h.classIndex ≤ 59 ∧ h.nextFree = 0 ∧ b.capacity = classCapacity h.classIndex ∧
  0 < h.base ∧ h.base % 8 = 0 ∧ h.base + 16 + b.capacity ≤ maxWord ∧ b.sized

def separated (a : Header) (b : Block) (c : Header) (d : Block) : Prop :=
  a.base + 16 + b.capacity ≤ c.base ∨ c.base + 16 + d.capacity ≤ a.base

def findHeader (p : Addr) : List (Addr × Option Header) → Option Header
  | [] => none
  | (q, h) :: rest => if p = q then h else findHeader p rest

structure Heap where
  payload : Mem
  headers : List (Addr × Option Header)
  deriving DecidableEq, Repr

def Heap.header (h : Heap) (p : Addr) : Option Header := findHeader p h.headers

def Heap.setHeader (h : Heap) (p : Addr) (a : Option Header) : Heap :=
  { h with headers := (p,a) :: h.headers }

@[simp] theorem header_set_same (h : Heap) (p : Addr) (a : Option Header) :
    (h.setHeader p a).header p = a := by simp [Heap.setHeader, Heap.header, findHeader]

theorem header_set_other (h : Heap) (p q : Addr) (a : Option Header) (hne : q ≠ p) :
    (h.setHeader p a).header q = h.header q := by
  simp [Heap.setHeader, Heap.header, findHeader, hne]

def Heap.resolve (h : Heap) (p : Pointer) : Option Header := do
  let a ← h.header p.epoch
  if p.address = a.base + 16 then some a else none

def Heap.setPayload (h : Heap) (p : Addr) (b : Block) : Heap :=
  { h with payload := h.payload.put p (some b) }

def Heap.alloc (h : Heap) (a : Header) (b : Block) : Heap :=
  { (h.setHeader h.payload.next (some a)) with payload := h.payload.alloc b }

def Heap.retire (h : Heap) (p : Addr) : Heap :=
  { (h.setHeader p none) with payload := h.payload.put p none }

def Heap.changeClass (h : Heap) (p : Addr) (k : Nat) : Heap :=
  match h.header p with
  | none => h
  | some a => h.setHeader p (some { a with classIndex := k })

@[simp] theorem changeClass_payload (h : Heap) (p k : Nat) :
    (h.changeClass p k).payload = h.payload := by
  unfold Heap.changeClass; split <;> rfl

structure WellFormed (h : Heap) : Prop where
  fresh : Fresh h.payload
  live : ∀ p, (h.header p).isSome = (h.payload.get p).isSome
  metadata : ∀ p a b, h.header p = some a → h.payload.get p = some b → a.valid b
  disjoint : ∀ p q a b c d, p ≠ q →
    h.header p = some a → h.payload.get p = some b →
    h.header q = some c → h.payload.get q = some d → separated a b c d

/-- The selected host outcome supplies the actual destination address.
    Pooled allocation cannot overlap even the old live block. A successful
    remap may keep/overlap its own old mapping, but not an unrelated live block.
    A moved remap returns a different base; in-place keeps the old base. -/
def Placement (h : Heap) (old : Addr) (base cap : Nat) (excludeOld : Bool) : Prop :=
  0 < base ∧ base % 8 = 0 ∧ base + 16 + cap ≤ maxWord ∧
  ∀ q a b, h.header q = some a → h.payload.get q = some b →
    (excludeOld = false ∨ q ≠ old) →
    base + 16 + cap ≤ a.base ∨ a.base + 16 + b.capacity ≤ base

def newHeader (base k : Nat) : Header := ⟨base,k,0⟩

def allocEffect (h : Heap) (base k : Nat) : Heap :=
  h.alloc (newHeader base k) ⟨classCapacity k, []⟩

/-- Raw copy observes only fully initialized representations. An incomplete
    last word is not an initialized element; unobserved padding is omitted. -/
def copyEffect (h : Heap) (dst : Addr) (old : Block) (cap bytes : Nat) : Heap :=
  h.setPayload dst ⟨cap, old.cells.take (bytes / stride)⟩

/-- raw_remap preserves the old header bytes, including next_free, until the
    source's separate raw_store64 updates class. It consumes the old mapping
    on a moving success, not on failure. -/
def remapEffect (h : Heap) (p : Addr) (a : Header) (old : Block)
    (base oldBytes newBytes : Nat) (inPlace : Bool) : Heap :=
  let b := Block.mk (newBytes - 16) old.cells
  if oldBytes ≠ old.capacity + 16 then h else
  if inPlace then h.setPayload p b
  else (h.alloc { a with base := base } b).retire p

/-- These are *projected* primitive/callee effects, not claims about every byte
    in the host. Equalities are explicit hypotheses in the theorem. In
    particular allocate/release summarize the unverified region/free-list
    implementation, and refusal is the state at terminal raw_fail. -/
structure Host where
  allocate : Heap → Nat → Nat → Heap
  copy : Heap → Addr → Block → Nat → Nat → Heap
  remap : Heap → Addr → Header → Block → Nat → Nat → Nat → Bool → Heap
  release : Heap → Addr → Heap
  refuse : Heap → Heap

structure HostLaws (host : Host) : Prop where
  allocation : host.allocate = allocEffect
  orderedCopy : host.copy = copyEffect
  remapSuccess : host.remap = remapEffect
  releaseSuccess : host.release = Heap.retire
  terminalRefusal : host.refuse = id

def referenceHost : Host := ⟨allocEffect,copyEffect,remapEffect,Heap.retire,id⟩

theorem referenceLaws : HostLaws referenceHost := ⟨rfl,rfl,rfl,rfl,rfl⟩

theorem host_eq {host : Host} (laws : HostLaws host) : host = referenceHost := by
  cases host
  rcases laws with ⟨h1,h2,h3,h4,h5⟩
  simp only at *
  simp [referenceHost, h1,h2,h3,h4,h5]

/-- The source recognizer supplies these syntactic choices; callers do not
    select a semantic variant by name. Null input is outside this slice. -/
structure Program where
  doubleKeep : Bool := false
  shortCopy : Bool := false
  swapAfterCopy : Bool := false
  omitRelease : Bool := false
  earlyHeader : Bool := false
  deriving DecidableEq, Repr

def good : Program := {}

inductive Result where
  | refused (heap : Heap)
  | returned (heap : Heap) (pointer : Pointer)
  deriving DecidableEq, Repr

def Result.project : Result → Outcome
  | .refused h => .refused h.payload
  | .returned h p => .returned h.payload p.epoch

def swapPrefix (xs : List Elem) : List Elem :=
  match xs with
  | a :: b :: rest => b :: a :: rest
  | _ => []

def swapAt (h : Heap) (p : Addr) : Heap :=
  match h.payload.get p with
  | none => h
  | some b => h.setPayload p {b with cells := swapPrefix b.cells}

/-- Source-level schedule for the non-null path. A failed allocation/remap
    reaches terminal raw_fail; no descriptor update or destructor is executed.
    The early-header mutant moves the store across that failure cut. -/
def run (prog : Program) (host : Host) (h : Heap) (p : Pointer)
    (bytes : Nat) (choice : Choice) (base : Nat) : Option Result := do
  let a ← h.resolve p
  let old ← h.payload.get p.epoch
  let oldSize := classCapacity a.classIndex
  if bytes ≤ (if prog.doubleKeep then (oldSize * 2) % (maxWord + 1) else oldSize) then
    pure (.returned h p)
  else
    match sourceClass bytes with
    | none => pure (.refused (host.refuse h))
    | some k =>
      if dedicatedLimit < oldSize then
        let stage := if prog.earlyHeader then h.changeClass p.epoch k else h
        if choice = .refuse then pure (.refused (host.refuse stage))
        else
          let inPlace := choice = .inPlace
          let newId := if inPlace then p.epoch else h.payload.next
          let newBase := if inPlace then a.base else base
          let sourceHeader := if prog.earlyHeader then {a with classIndex := k} else a
          let moved := host.remap stage p.epoch sourceHeader old newBase (oldSize + 16) (classCapacity k + 16) inPlace
          let done := if prog.earlyHeader then moved else moved.changeClass newId k
          pure (.returned done ⟨newBase + 16,newId⟩)
      else
        if choice = .refuse then pure (.refused (host.refuse h))
        else
          let newId := h.payload.next
          let allocated := host.allocate h base k
          let copied := host.copy allocated newId old (classCapacity k)
            (if prog.shortCopy then oldSize - 1 else oldSize)
          let swapped := if prog.swapAfterCopy then swapAt copied newId else copied
          let done := if prog.omitRelease then swapped else host.release swapped p.epoch
          pure (.returned done ⟨base + 16,newId⟩)

theorem resolve_of {h : Heap} {p : Pointer} {a : Header}
    (ha : h.header p.epoch = some a) (hp : p.address = a.base + 16) :
    h.resolve p = some a := by simp [Heap.resolve, ha, hp]

theorem full_copy {old : Block} (hw : old.sized) :
    old.cells.take (old.capacity / stride) = old.cells := by
  apply List.take_of_length_le
  unfold Block.sized stride at hw
  unfold stride
  omega

/-- The actual class read, computed size class, copy length and branch order
    project to slice 5's *existing executable allocator*, not just a similar
    postcondition. Host agreements are explicit hypotheses. -/
theorem run_project {host : Host} (laws : HostLaws host)
    {h : Heap} {p : Pointer} {a : Header} {old : Block}
    (hf : Fresh h.payload) (ha : h.header p.epoch = some a)
    (hp : p.address = a.base + 16) (ho : h.payload.get p.epoch = some old)
    (hv : a.valid old) (bytes : Nat) (choice : Choice) (base : Nat) :
    (run good host h p bytes choice base).map Result.project =
      reallocate .good h.payload (some p.epoch) bytes choice := by
  rw [host_eq laws]
  have hr := resolve_of ha hp
  have hs := hv.2.2.1
  have hw := hv.2.2.2.2.2.2
  by_cases hk : bytes ≤ old.capacity
  · simp [run, good, hr, ho, ← hs, hk, reallocate, keep, Result.project]
  · cases hc : sourceClass bytes with
    | none =>
      have hc' : payloadCapacity bytes = none := by rw [← sourceClass_refines, hc]; rfl
      simp [run, good, hr, ho, ← hs, hk, hc, hc', referenceHost, Result.project, reallocate, keep]
    | some k =>
      have hc' : payloadCapacity bytes = some (classCapacity k) := by
        rw [← sourceClass_refines, hc]; rfl
      have hg : old.capacity ≤ classCapacity k := by
        have := (sourceClass_capacity hc).1
        omega
      by_cases hd : dedicatedLimit < old.capacity
      · by_cases hc0 : choice = .refuse
        · simp [run, good, hr, ho, ← hs, hk, hc, hc', hd, hc0, referenceHost, Result.project, reallocate, keep]
        · by_cases hi : choice = .inPlace
          · simp [run, good, hr, ho, ← hs, hk, hc, hc', hd, hc0, hi, referenceHost,
              remapEffect, Heap.setPayload, Result.project, reallocate, keep, dedicatedMove, relocated]
          · simp [run, good, hr, ho, ← hs, hk, hc, hc', hd, hc0, hi, referenceHost,
              remapEffect, Heap.alloc, Heap.retire, Result.project, reallocate, keep, dedicatedMove, relocated]
      · by_cases hc0 : choice = .refuse
        · simp [run, good, hr, ho, ← hs, hk, hc, hc', hd, hc0, referenceHost, Result.project, reallocate, keep]
        · simp [run, good, hr, ho, ← hs, hk, hc, hc', hd, hc0, referenceHost,
            allocEffect, copyEffect, Heap.alloc, Heap.setPayload, Heap.retire, Result.project,
            reallocate, keep, pooled_move_eq hf ho hg, full_copy hw]

end AllocatorRefinement
