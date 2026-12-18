import Std

/-!
Council D4 / slice 5. Extends P9's never-reused block identities to sized
payloads. A cell is the eight-byte representation of a non-Copy resource
identity. Physical copying copies representations, NOT the ownership token.
The model is not a parser or an implementation of velvalia IR.
-/
namespace MovingVec

abbrev Addr := Nat
abbrev Elem := Nat
def stride : Nat := 8
def maxWord : Nat := 18446744073709551615
def dedicatedLimit : Nat := 1048576

structure Block where
  capacity : Nat -- actual payload bytes, not the vector's advertised length
  cells : List Elem -- initialized prefix; all other bytes are unspecified
  deriving DecidableEq, Repr

def Block.sized (b : Block) : Prop := b.cells.length * stride ≤ b.capacity

/-- A finite shadowing map. Tombstones and fresh identities model incarnations,
    not a claim that the native allocator never reuses numeric addresses. -/
structure Mem where
  next : Addr
  entries : List (Addr × Option Block)
  deriving DecidableEq, Repr

def findBlock (p : Addr) : List (Addr × Option Block) → Option Block
  | [] => none
  | (q, b) :: rest => if p = q then b else findBlock p rest

def Mem.get (m : Mem) (p : Addr) : Option Block := findBlock p m.entries
def Mem.put (m : Mem) (p : Addr) (b : Option Block) : Mem :=
  { m with entries := (p, b) :: m.entries }

@[simp] theorem get_put_same (m : Mem) (p : Addr) (b : Option Block) :
    (m.put p b).get p = b := by simp [Mem.get, Mem.put, findBlock]

theorem get_put_other (m : Mem) (p q : Addr) (b : Option Block) (h : q ≠ p) :
    (m.put p b).get q = m.get q := by simp [Mem.get, Mem.put, findBlock, h]

def Fresh (m : Mem) : Prop := ∀ p, m.next ≤ p → m.get p = none

theorem live_below {m : Mem} {p : Addr} {b : Block}
    (hf : Fresh m) (hb : m.get p = some b) : p < m.next := by
  by_cases h : p < m.next
  · exact h
  · exfalso
    have := hf p (Nat.le_of_not_gt h)
    simp [hb] at this

theorem fresh_put {m : Mem} (hf : Fresh m) {p : Addr} (hp : p < m.next)
    (b : Option Block) : Fresh (m.put p b) := by
  intro q hq
  rw [get_put_other _ _ _ _ (Nat.ne_of_gt (Nat.lt_of_lt_of_le hp hq))]
  exact hf q hq

def Mem.alloc (m : Mem) (b : Block) : Mem :=
  { m.put m.next (some b) with next := m.next + 1 }

@[simp] theorem get_alloc (m : Mem) (b : Block) : (m.alloc b).get m.next = some b := by
  simp [Mem.alloc, Mem.get, Mem.put, findBlock]

theorem get_alloc_other (m : Mem) (b : Block) (q : Addr) (h : q ≠ m.next) :
    (m.alloc b).get q = m.get q := by simp [Mem.alloc, Mem.get, Mem.put, findBlock, h]

theorem fresh_alloc (m : Mem) (hf : Fresh m) (b : Block) : Fresh (m.alloc b) := by
  intro q hq
  change m.next + 1 ≤ q at hq
  rw [get_alloc_other _ _ _ (Nat.ne_of_gt (Nat.lt_of_succ_le hq))]
  exact hf q (Nat.le_of_lt (Nat.lt_of_succ_le hq))

/-- Size-class loop: start at 16, double until sufficient; model the source's
    doubling and header-add overflow checks using Nat, not wrapping arithmetic.
    A refusal (none) is not a successful allocation. The fuel is a bound on the
    number of doublings of a u64 from 16, not an application resource limit. -/
def roundClass : Nat → Nat → Nat → Option Nat
  | 0, bytes, size =>
    if bytes ≤ size ∧ size + 16 ≤ maxWord then some size else none
  | fuel + 1, bytes, size =>
    if bytes ≤ size then
      if size + 16 ≤ maxWord then some size else none
    else if size ≤ maxWord / 2 then roundClass fuel bytes (size * 2)
    else none

def payloadCapacity (bytes : Nat) : Option Nat := roundClass 59 bytes 16

theorem roundClass_sound (fuel bytes size cap : Nat)
    (h : roundClass fuel bytes size = some cap) :
    bytes ≤ cap ∧ cap + 16 ≤ maxWord ∧ size ≤ cap := by
  induction fuel generalizing size with
  | zero =>
    simp only [roundClass] at h
    split at h
    · rename_i hc
      cases h
      exact ⟨hc.1, hc.2, Nat.le_refl _⟩
    · contradiction
  | succ fuel ih =>
    simp only [roundClass] at h
    split at h
    · rename_i hs
      split at h
      · rename_i ha
        cases h
        exact ⟨hs, ha, Nat.le_refl _⟩
      · contradiction
    · split at h
      · have ⟨hb, hh, hg⟩ := ih (size * 2) h
        exact ⟨hb, hh, by omega⟩
      · contradiction

theorem capacity_sound {bytes cap : Nat} (h : payloadCapacity bytes = some cap) :
    bytes ≤ cap ∧ cap + 16 ≤ maxWord := by
  exact ⟨(roundClass_sound 59 bytes 16 cap h).1, (roundClass_sound 59 bytes 16 cap h).2.1⟩

inductive Variant where
  | good | tooSmall | transpose
  deriving DecidableEq, Repr

/-- P7 changes only the keep branch. Transposition changes only physical
    relocation order, leaving capacity and initialized length untouched. -/
def keep (v : Variant) (bytes cap : Nat) : Bool :=
  decide (bytes ≤ if v = .tooSmall then cap * 2 else cap)

def relocated (v : Variant) (xs : List Elem) : List Elem :=
  if v = .transpose then
    match xs with
    | a :: b :: rest => b :: a :: rest
    | _ => xs
  else xs

inductive Choice where
  | refuse | move | inPlace
  deriving DecidableEq, Repr

/-- Raw byte reads and frees know no ownership, loans or destructors. -/
def rawRead (m : Mem) (p : Addr) (i : Nat) : Option Elem := do
  let b ← m.get p
  if (i + 1) * stride ≤ b.capacity then b.cells[i]? else none

def rawFree (m : Mem) (p : Addr) : Option Mem := do
  let _ ← m.get p
  pure (m.put p none)

/-- The pooled source copies old_size bytes. We require a distinct live
    destination, large enough for the entire payload, initially empty. Only
    initialized representations are observed. Padding is not observed. -/
def rawCopy (v : Variant) (m : Mem) (src dst bytes : Nat) : Option Mem := do
  let old ← m.get src
  let new ← m.get dst
  if src ≠ dst ∧ bytes = old.capacity ∧ bytes ≤ new.capacity ∧ new.cells = [] then
    pure (m.put dst (some { new with cells := relocated v old.cells }))
  else none

def pooledMove (v : Variant) (m : Mem) (p : Addr) (old : Block) (cap : Nat) : Option Mem := do
  let copied ← rawCopy v (m.alloc ⟨cap, []⟩) p m.next old.capacity
  rawFree copied p

/-- Source raw_remap is one host operation. Its successful alternatives
    preserve the old representations; the mutation of order is deliberately
    injected here too to test the public law independently of the route. -/
def dedicatedMove (v : Variant) (m : Mem) (p : Addr) (old : Block) (cap : Nat)
    (choice : Choice) : Mem × Addr :=
  let b := Block.mk cap (relocated v old.cells)
  if choice = .inPlace then (m.put p (some b), p)
  else ((m.alloc b).put p none, m.next)

inductive Outcome where
  | refused (mem : Mem)
  | returned (mem : Mem) (ptr : Addr)
  deriving DecidableEq, Repr

/-- The real reallocate's branch structure, including null input (none),
    no-shrink, the old_size > 1 MiB cutoff, and pooled alloc/copy/release.
    Refused represents raw_fail before the move, not a recoverable return
    of the current runtime. None is an invalid raw access/fault. -/
def reallocate (v : Variant) (m : Mem) (ptr : Option Addr) (bytes : Nat)
    (choice : Choice) : Option Outcome :=
  match ptr with
  | none =>
    match payloadCapacity bytes with
    | none => some (.refused m)
    | some cap =>
      if choice = .refuse then some (.refused m)
      else some (.returned (m.alloc ⟨cap, []⟩) m.next)
  | some p => do
    let old ← m.get p
    if keep v bytes old.capacity then pure (.returned m p)
    else
      match payloadCapacity bytes with
      | none => pure (.refused m)
      | some cap =>
        if choice = .refuse then pure (.refused m)
        else if dedicatedLimit < old.capacity then
          let (m', p') := dedicatedMove v m p old cap choice
          pure (.returned m' p')
        else
          let m' ← pooledMove v m p old cap
          pure (.returned m' m.next)

/-- An independent client requirement: order, actual capacity, old incarnation
    retirement when moved, a frame for unrelated blocks, and freshness. -/
def Contract (before : Mem) (ptr : Option Addr) (xs : List Elem) (bytes : Nat) :
    Outcome → Prop
  | .refused after => after = before
  | .returned after p =>
    (∃ b, after.get p = some b ∧ bytes ≤ b.capacity ∧ b.cells = xs ∧ b.sized) ∧
    (∀ old, ptr = some old → old ≠ p → after.get old = none) ∧
    (∀ q, q ≠ p → ptr ≠ some q → after.get q = before.get q) ∧
    (ptr ≠ some p → before.next ≤ p ∧ before.get p = none) ∧ Fresh after

def Input (m : Mem) (ptr : Option Addr) (xs : List Elem) : Prop :=
  Fresh m ∧ match ptr with
  | none => xs = []
  | some p => ∃ b, m.get p = some b ∧ b.cells = xs ∧ b.sized

/-- Physical copy intermediate: two byte representations, both in range.
    An ownership token is NOT part of Block. A staged destination must not
    get a second logical owner. This is the concrete copy-before-retire cut. -/
theorem pooled_copy_stage {m : Mem} {p : Addr} {old : Block} {cap : Nat}
    (hf : Fresh m) (ho : m.get p = some old) (hc : old.capacity ≤ cap) :
    let stage := (m.alloc ⟨cap, []⟩).put m.next (some ⟨cap, old.cells⟩)
    rawCopy .good (m.alloc ⟨cap, []⟩) p m.next old.capacity = some stage ∧
    stage.get p = some old ∧ stage.get m.next = some ⟨cap, old.cells⟩ := by
  have hp := live_below hf ho
  have hn : p ≠ m.next := Nat.ne_of_lt hp
  have h1 := get_alloc_other m ⟨cap, []⟩ p hn
  simp [rawCopy, h1, ho, hn, hc, relocated, get_put_other _ _ _ _ hn]

theorem pooled_move_eq {m : Mem} {p : Addr} {old : Block} {cap : Nat}
    (hf : Fresh m) (ho : m.get p = some old) (hc : old.capacity ≤ cap) :
    pooledMove .good m p old cap =
      some (((m.alloc ⟨cap, []⟩).put m.next (some ⟨cap, old.cells⟩)).put p none) := by
  have hs := pooled_copy_stage hf ho hc
  simp [pooledMove, hs.1, rawFree, hs.2.1]

theorem contract_alloc {m : Mem} {xs : List Elem} {bytes cap : Nat}
    (hf : Fresh m) (he : xs = []) (hc : bytes ≤ cap) :
    Contract m none xs bytes (.returned (m.alloc ⟨cap, []⟩) m.next) := by
  subst xs
  refine ⟨⟨_, get_alloc _ _, hc, rfl, by simp [Block.sized]⟩, ?_, ?_, ?_, fresh_alloc _ hf _⟩
  · intro old h; contradiction
  · intro q hn _; exact get_alloc_other _ _ _ hn
  · intro _; exact ⟨Nat.le_refl _, hf _ (Nat.le_refl _)⟩

theorem contract_keep {m : Mem} {p : Addr} {old : Block} {xs : List Elem} {bytes : Nat}
    (hf : Fresh m) (ho : m.get p = some old) (he : old.cells = xs)
    (hw : old.sized) (hc : bytes ≤ old.capacity) :
    Contract m (some p) xs bytes (.returned m p) := by
  refine ⟨⟨old, ho, hc, he, hw⟩, ?_, ?_, ?_, hf⟩
  · intro q h hn; cases h; contradiction
  · intros; rfl
  · intro hn; exact False.elim (hn rfl)

theorem contract_inPlace {m : Mem} {p : Addr} {old : Block} {xs : List Elem} {bytes cap : Nat}
    (hf : Fresh m) (ho : m.get p = some old) (he : old.cells = xs)
    (hw : old.sized) (hc : bytes ≤ cap) (hg : old.capacity ≤ cap) :
    Contract m (some p) xs bytes (.returned (m.put p (some ⟨cap, old.cells⟩)) p) := by
  refine ⟨⟨_, get_put_same _ _ _, hc, he, Nat.le_trans hw hg⟩, ?_, ?_, ?_,
    fresh_put hf (live_below hf ho) _⟩
  · intro q h hn; cases h; contradiction
  · intro q hn _; exact get_put_other _ _ _ _ hn
  · intro hn; exact False.elim (hn rfl)

theorem contract_moved {m : Mem} {p : Addr} {old : Block} {xs : List Elem}
    {bytes cap : Nat} (hf : Fresh m) (ho : m.get p = some old)
    (he : old.cells = xs) (hw : old.sized) (hc : bytes ≤ cap) (hg : old.capacity ≤ cap)
    (start : Block) :
    Contract m (some p) xs bytes
      (.returned (((m.alloc start).put m.next (some ⟨cap, old.cells⟩)).put p none) m.next) := by
  have hp := live_below hf ho
  have hne : m.next ≠ p := Nat.ne_of_gt hp
  have hfa := fresh_alloc m hf start
  have hfa' := fresh_put hfa (p := m.next) (by simp [Mem.alloc, Mem.put]) (some ⟨cap, old.cells⟩)
  have hp' : p < ((m.alloc start).put m.next (some ⟨cap, old.cells⟩)).next := by
    exact Nat.lt_succ_of_lt hp
  refine ⟨⟨⟨cap, old.cells⟩, ?_, hc, he, Nat.le_trans hw hg⟩, ?_, ?_, ?_, fresh_put hfa' hp' none⟩
  · rw [get_put_other _ _ _ _ hne, get_put_same]
  · intro q h _; cases h; exact get_put_same _ _ _
  · intro q hn hq
    have hqp : q ≠ p := by intro h; subst q; exact hq rfl
    rw [get_put_other _ _ _ _ hqp, get_put_other _ _ _ _ hn, get_alloc_other _ _ _ hn]
  · intro _; exact ⟨Nat.le_refl _, hf _ (Nat.le_refl _)⟩

theorem contract_remap_move {m : Mem} {p : Addr} {old : Block} {xs : List Elem}
    {bytes cap : Nat} (hf : Fresh m) (ho : m.get p = some old)
    (he : old.cells = xs) (hw : old.sized) (hc : bytes ≤ cap) (hg : old.capacity ≤ cap) :
    Contract m (some p) xs bytes
      (.returned ((m.alloc ⟨cap, old.cells⟩).put p none) m.next) := by
  have hp := live_below hf ho
  refine ⟨⟨⟨cap, old.cells⟩, ?_, hc, he, Nat.le_trans hw hg⟩, ?_, ?_, ?_,
    fresh_put (fresh_alloc m hf _) (Nat.lt_succ_of_lt hp) none⟩
  · rw [get_put_other _ _ _ _ (Nat.ne_of_gt hp), get_alloc]
  · intro q h _; cases h; exact get_put_same _ _ _
  · intro q hn hq
    have hqp : q ≠ p := by intro h; subst q; exact hq rfl
    rw [get_put_other _ _ _ _ hqp, get_alloc_other _ _ _ hn]
  · intro _; exact ⟨Nat.le_refl _, hf _ (Nat.le_refl _)⟩

/-- All allocator choices, all finite ordered prefixes and all requests in
    the model: the good implementation is total as success OR refusal and
    satisfies the independent client contract. Invalid input is excluded. -/
theorem good_reallocate {m : Mem} {ptr : Option Addr} {xs : List Elem}
    (hi : Input m ptr xs) (bytes : Nat) (choice : Choice) :
    ∃ out, reallocate .good m ptr bytes choice = some out ∧ Contract m ptr xs bytes out := by
  cases ptr with
  | none =>
    have ⟨hf, he⟩ := hi
    cases hcap : payloadCapacity bytes with
    | none => exact ⟨.refused m, by simp [reallocate, hcap], rfl⟩
    | some cap =>
      by_cases hch : choice = .refuse
      · exact ⟨.refused m, by simp [reallocate, hcap, hch], rfl⟩
      · exact ⟨_, by simp [reallocate, hcap, hch], contract_alloc hf he (capacity_sound hcap).1⟩
  | some p =>
    obtain ⟨hf, old, ho, he, hw⟩ := hi
    by_cases hk : bytes ≤ old.capacity
    · exact ⟨_, by simp [reallocate, ho, keep, hk], contract_keep hf ho he hw hk⟩
    · cases hcap : payloadCapacity bytes with
      | none => exact ⟨.refused m, by simp [reallocate, ho, keep, hk, hcap], rfl⟩
      | some cap =>
        have hc := (capacity_sound hcap).1
        have hg : old.capacity ≤ cap := by omega
        by_cases hch : choice = .refuse
        · exact ⟨.refused m, by simp [reallocate, ho, keep, hk, hcap, hch], rfl⟩
        · by_cases hd : dedicatedLimit < old.capacity
          · by_cases hs : choice = .inPlace
            · exact ⟨_, by simp [reallocate, ho, keep, hk, hcap, hch, hd, dedicatedMove, hs, relocated],
                contract_inPlace hf ho he hw hc hg⟩
            · exact ⟨_, by simp [reallocate, ho, keep, hk, hcap, hch, hd, dedicatedMove, hs, relocated],
                contract_remap_move hf ho he hw hc hg⟩
          · exact ⟨_, by simp [reallocate, ho, keep, hk, hcap, hch, hd, pooled_move_eq hf ho hg],
              contract_moved hf ho he hw hc hg ⟨cap, []⟩⟩


theorem roundClass_power (fuel bytes size cap : Nat)
    (h : roundClass fuel bytes size = some cap) :
    ∃ k, k ≤ fuel ∧ cap = size * 2 ^ k := by
  induction fuel generalizing size with
  | zero =>
    simp only [roundClass] at h
    split at h
    · cases h
      exact ⟨0, Nat.le_refl _, by simp⟩
    · contradiction
  | succ fuel ih =>
    simp only [roundClass] at h
    split at h
    · split at h
      · cases h
        exact ⟨0, Nat.zero_le _, by simp⟩
      · contradiction
    · split at h
      · obtain ⟨k, hk, he⟩ := ih (size * 2) h
        exact ⟨k + 1, Nat.succ_le_succ hk, by
          rw [he, Nat.pow_succ]; ac_rfl⟩
      · contradiction

theorem roundClass_minimal (fuel bytes size cap : Nat)
    (h : roundClass fuel bytes size = some cap) :
    cap = size ∨ cap / 2 < bytes := by
  induction fuel generalizing size with
  | zero =>
    simp only [roundClass] at h
    split at h
    · cases h; exact Or.inl rfl
    · contradiction
  | succ fuel ih =>
    simp only [roundClass] at h
    split at h
    · split at h
      · cases h; exact Or.inl rfl
      · contradiction
    · rename_i hsmall
      split at h
      · rcases ih (size * 2) h with he | he
        · right; rw [he]; omega
        · exact Or.inr he
      · contradiction

/-- The finite fuel cannot turn a representable request into a spurious
    size-class failure: there are 59 doublings from 16 to 2^63. -/
theorem roundClass_complete (fuel bytes size : Nat)
    (hmax : size * 2 ^ fuel = 9223372036854775808)
    (hbytes : bytes ≤ 9223372036854775808) :
    ∃ cap, roundClass fuel bytes size = some cap := by
  have hpow : 1 ≤ 2 ^ fuel := Nat.one_le_two_pow
  have hsize : size ≤ 9223372036854775808 := by
    rw [← hmax]
    simpa using Nat.mul_le_mul_left size hpow
  have hadd : size + 16 ≤ maxWord := by unfold maxWord; omega
  induction fuel generalizing size with
  | zero =>
    simp at hmax
    exact ⟨size, by simp [roundClass, hmax, hbytes, maxWord]⟩
  | succ fuel ih =>
    by_cases hle : bytes ≤ size
    · exact ⟨size, by simp [roundClass, hle, hadd]⟩
    · have he : (size * 2) * 2 ^ fuel = 9223372036854775808 := by
        rw [← hmax, Nat.pow_succ]; ac_rfl
      have hpow' : 1 ≤ 2 ^ fuel := Nat.one_le_two_pow
      have hdouble : size * 2 ≤ 9223372036854775808 := by
        rw [← he]
        simpa using Nat.mul_le_mul_left (size * 2) hpow'
      have hguard : size ≤ maxWord / 2 := by unfold maxWord; omega
      have hsize' : size * 2 ≤ 9223372036854775808 := hdouble
      have hadd' : size * 2 + 16 ≤ maxWord := by unfold maxWord; omega
      obtain ⟨cap, hc⟩ := ih (size * 2) he hpow' hsize' hadd'
      exact ⟨cap, by simp [roundClass, hle, hguard, hc]⟩

theorem payload_class_exact (bytes : Nat) (h : bytes ≤ 9223372036854775808) :
    ∃ cap k, payloadCapacity bytes = some cap ∧ k ≤ 59 ∧ cap = 16 * 2 ^ k ∧
      bytes ≤ cap ∧ (cap = 16 ∨ cap / 2 < bytes) := by
  obtain ⟨cap, hc⟩ := roundClass_complete 59 bytes 16 (by decide) h
  obtain ⟨k, hk, he⟩ := roundClass_power 59 bytes 16 cap hc
  exact ⟨cap, k, hc, hk, he, (capacity_sound hc).1, roundClass_minimal 59 bytes 16 cap hc⟩

/-- A decidable projection of the public contract, NOT a runtime guard or
    a replacement for the universal theorem. It suffices to falsify that
    theorem for a candidate on a concrete input. -/
def observe (before : Mem) (xs : List Elem) (bytes : Nat) : Option Outcome → Bool
  | none => false
  | some (.refused after) => decide (after = before)
  | some (.returned after q) =>
    match after.get q with
    | none => false
    | some b => decide (bytes ≤ b.capacity ∧ b.cells = xs ∧ b.cells.length * stride ≤ b.capacity)

theorem contract_observed {m : Mem} {ptr : Option Addr} {xs : List Elem}
    {bytes : Nat} {out : Outcome} (h : Contract m ptr xs bytes out) :
    observe m xs bytes (some out) = true := by
  cases out with
  | refused after => simp [observe, show after = m from h]
  | returned after q =>
    obtain ⟨⟨b, hb, hc, he, hw⟩, _⟩ := h
    simp [observe, hb, hc, he, show xs.length * stride ≤ b.capacity from he ▸ hw]

/-- Successful host allocation (or the no-allocation keep path) is not
    allowed to masquerade as a refusal. -/
theorem good_success {m : Mem} {p : Addr} {old : Block} {bytes cap : Nat}
    (hf : Fresh m) (ho : m.get p = some old) (hcap : payloadCapacity bytes = some cap)
    (choice : Choice) (hch : choice ≠ .refuse) :
    ∃ m' q, reallocate .good m (some p) bytes choice = some (.returned m' q) := by
  by_cases hk : bytes ≤ old.capacity
  · exact ⟨m, p, by simp [reallocate, ho, keep, hk]⟩
  · have hg : old.capacity ≤ cap := by
      have := (capacity_sound hcap).1
      omega
    by_cases hd : dedicatedLimit < old.capacity
    · exact ⟨(dedicatedMove .good m p old cap choice).1, (dedicatedMove .good m p old cap choice).2, by simp [reallocate, ho, keep, hk, hcap, hch, hd]⟩
    · exact ⟨((m.alloc ⟨cap, []⟩).put m.next (some ⟨cap, old.cells⟩)).put p none, m.next, by simp [reallocate, ho, keep, hk, hcap, hch, hd, pooled_move_eq hf ho hg]⟩

end MovingVec
