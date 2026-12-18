import Std

namespace SplitPartitions

abbrev Cell := Nat
abbrev Footprint := Cell → Prop

def Within (a b : Footprint) : Prop := ∀ c, a c → b c
def Separate (a b : Footprint) : Prop := ∀ c, a c → b c → False
def meet (a b : Footprint) : Footprint := fun c => a c ∧ b c

-- Logical cells, not byte addresses. Each successful split has two children
-- within the exclusive input. The children need not cover the input.
structure Split where
  input : Footprint
  left : Footprint
  right : Footprint
  leftWithin : Within left input
  rightWithin : Within right input
  separate : Separate left right

def Split.child (s : Split) (side : Bool) : Footprint :=
  if side then s.right else s.left

theorem child_within (s : Split) (side : Bool) :
    Within (s.child side) s.input := by
  cases side
  · exact s.leftWithin
  · exact s.rightWithin

theorem children_separate (s : Split) {a b : Bool} (h : a ≠ b) :
    Separate (s.child a) (s.child b) := by
  cases a <;> cases b
  · exact False.elim (h rfl)
  · exact s.separate
  · intro c hc hd
    exact s.separate c hd hc
  · exact False.elim (h rfl)

-- A layout assigns a disjoint logical cell footprint to every in-bounds
-- element. Singleton footprints are the flat-slice instance; larger footprints
-- permit nested aggregates. i and j are arbitrary run-time selections.
def indexedSplit {n : Nat} (input : Footprint) (layout : Fin n → Footprint)
    (inside : ∀ k, Within (layout k) input)
    (distinct : ∀ i j, i ≠ j → Separate (layout i) (layout j))
    (i j : Fin n) (hne : i ≠ j) : Split :=
  ⟨input, layout i, layout j, inside i, inside j, distinct i j hne⟩

def bounded (n : Nat) : Footprint := fun c => c < n
def singleton (i : Nat) : Footprint := fun c => c = i

def flatSplit {n : Nat} (i j : Fin n) (hne : i ≠ j) : Split :=
  indexedSplit (bounded n) (fun k => singleton k.val)
    (by intro k c hc; exact hc ▸ k.isLt)
    (by
      intro a b hab c ha hb
      apply hab
      apply Fin.ext
      exact ha.symm.trans hb)
    i j hne

-- Static checker keys use two Nat components; the model only mints sides 0/1.
abbrev Key := Nat × Nat
abbrev StaticPath := List Key

-- Exact first-difference loop of kernel.vva, with the common-prefix iteration
-- expressed as recursion. Exhausting either list returns false.
def disjoint_partitions : StaticPath → StaticPath → Bool
  | a :: as, b :: bs =>
    if a == b then disjoint_partitions as bs else a.1 == b.1
  | _, _ => false

theorem common_prefix (a p q : StaticPath) :
    disjoint_partitions (a ++ p) (a ++ q) = disjoint_partitions p q := by
  induction a with
  | nil => rfl
  | cons e es ih => simp [disjoint_partitions, ih]

theorem prefix_refused (a b : StaticPath) :
    disjoint_partitions a (a ++ b) = false ∧
    disjoint_partitions (a ++ b) a = false := by
  have hl := common_prefix a [] b
  have hr := common_prefix a b []
  simpa [disjoint_partitions] using And.intro hl hr

theorem unrelated_refused (a p q : StaticPath) (x y : Key) (h : x.1 ≠ y.1) :
    disjoint_partitions (a ++ x :: p) (a ++ y :: q) = false := by
  rw [common_prefix]
  have hxy : x ≠ y := fun he => h (congrArg Prod.fst he)
  simp [disjoint_partitions, hxy, h]

-- The independent semantics retains dynamic events, not just checker keys.
-- Epoch is a witness for incarnation identity, not a checker-supplied key.
structure Event where
  site : Nat
  epoch : Nat
  split : Split

structure Edge where
  event : Event
  side : Bool

def Edge.key (e : Edge) : Key := (e.event.site, if e.side then 1 else 0)
def Edge.cells (e : Edge) : Footprint := e.event.split.child e.side

abbrev Path := List Edge
def keys (p : Path) : StaticPath := p.map Edge.key

-- A path denotes the root restricted by every selected child along it.
-- Intersections keep even malformed histories conservative; Valid below
-- additionally establishes that the actual input is contained in this prefix.
def denote (root : Footprint) : Path → Footprint
  | [] => root
  | e :: es => denote (meet root e.cells) es

def Valid (root : Footprint) : Path → Prop
  | [] => True
  | e :: es => Within e.event.split.input root ∧ Valid (meet root e.cells) es

theorem denote_within (root : Footprint) (p : Path) : Within (denote root p) root := by
  induction p generalizing root with
  | nil => exact fun _ h => h
  | cons e es ih =>
    intro c hc
    exact (ih (meet root e.cells) c hc).1

theorem denote_member {root : Footprint} {p : Path} {e : Edge} (h : e ∈ p) :
    Within (denote root p) e.cells := by
  induction p generalizing root with
  | nil => simp at h
  | cons a as ih =>
    intro c hc
    rcases List.mem_cons.mp h with rfl | ht
    · exact (denote_within (meet root e.cells) as c hc).2
    · exact ih ht c hc

theorem denote_append (root : Footprint) (a b : Path) :
    denote root (a ++ b) = denote (denote root a) b := by
  induction a generalizing root with
  | nil => rfl
  | cons e es ih => exact ih (meet root e.cells)

theorem valid_snoc {root : Footprint} {p : Path} {e : Edge}
    (hv : Valid root p) (hi : Within e.event.split.input (denote root p)) :
    Valid root (p ++ [e]) := by
  induction p generalizing root with
  | nil => exact ⟨hi, trivial⟩
  | cons a as ih => exact ⟨hv.1, ih hv.2 hi⟩

theorem valid_prefix_input {root : Footprint} {a b : Path} {e : Edge}
    (hv : Valid root (a ++ e :: b)) :
    Within e.event.split.input (denote root a) := by
  induction a generalizing root with
  | nil => exact hv.1
  | cons d ds ih => exact ih hv.2

theorem valid_prefix_denotation {root : Footprint} {a b : Path} {e : Edge}
    (hv : Valid root (a ++ e :: b)) :
    denote root (a ++ [e]) = e.cells := by
  have hi := valid_prefix_input hv
  rw [denote_append]
  change meet (denote root a) e.cells = e.cells
  funext c
  apply propext
  constructor
  · exact fun h => h.2
  · intro h
    exact ⟨hi c (child_within e.event.split e.side c h), h⟩

-- The checker predicate implies a pair of differing keys at the same site.
-- Nothing about disjointness is assumed in this combinatorial lemma.
theorem checker_witness {p q : Path}
    (h : disjoint_partitions (keys p) (keys q) = true) :
    ∃ e ∈ p, ∃ f ∈ q, e.key ≠ f.key ∧ e.event.site = f.event.site := by
  induction p generalizing q with
  | nil => simp [keys, disjoint_partitions] at h
  | cons e es ih =>
    cases q with
    | nil => simp [keys, disjoint_partitions] at h
    | cons f fs =>
      change (if e.key == f.key then disjoint_partitions (keys es) (keys fs)
        else e.key.1 == f.key.1) = true at h
      by_cases heq : e.key = f.key
      · have ht : disjoint_partitions (keys es) (keys fs) = true := by
          simpa [heq] using h
        obtain ⟨a, ha, b, hb, hk, hs⟩ := ih ht
        exact ⟨a, List.mem_cons_of_mem _ ha, b, List.mem_cons_of_mem _ hb, hk, hs⟩
      · have hs : e.event.site = f.event.site := by
          simpa [heq] using h
        exact ⟨e, List.mem_cons_self, f, List.mem_cons_self, heq, hs⟩

abbrev Live := List Path

-- All paths in live represent loans OR retained scoped effects, including
-- descendants that carry a site after its original loan has been dropped.
def Occurs (live : Live) (e : Edge) : Prop := ∃ p ∈ live, e ∈ p

def Fresh (live : Live) (site : Nat) : Prop :=
  ∀ e, Occurs live e → e.event.site ≠ site

def Coherent (live : Live) : Prop :=
  ∀ e f, Occurs live e → Occurs live f →
    e.event.site = f.event.site → e.event = f.event

def mint (live : Live) (parent : Path) (event : Event) : Live :=
  (parent ++ [⟨event, false⟩]) :: (parent ++ [⟨event, true⟩]) :: live

-- Retention may drop or copy paths, keep them in scoped effects, or introduce
-- empty paths for ordinary origin access. Acquisition copies a live prefix (or the empty owner path).
-- The guard is applied BEFORE any retirement, just like the checker.
-- guarded=false deliberately models deletion of the static-site refusal.
inductive Reachable (root : Footprint) (guarded : Bool) : Live → Prop
  | empty : Reachable root guarded []
  | retain {old next : Live} : Reachable root guarded old →
      (∀ p ∈ next, p = [] ∨ p ∈ old) → Reachable root guarded next
  | execute {old : Live} {parent : Path} (event : Event) :
      Reachable root guarded old →
      (parent = [] ∨ parent ∈ old) →
      Within event.split.input (denote root parent) →
      (guarded = true → Fresh old event.site) →
      Reachable root guarded (mint old parent event)

theorem mint_occurs {live : Live} {parent : Path} {event : Event} {e : Edge}
    (hp : parent = [] ∨ parent ∈ live) (he : Occurs (mint live parent event) e) :
    Occurs live e ∨ e.event = event := by
  have fromParent : e ∈ parent → Occurs live e := by
    intro hm
    rcases hp with h | h
    · simp [h] at hm
    · exact ⟨parent, h, hm⟩
  obtain ⟨p, hpl, hep⟩ := he
  simp only [mint, List.mem_cons] at hpl
  rcases hpl with h | h | h
  · subst p
    rcases List.mem_append.mp hep with h | h
    · exact Or.inl (fromParent h)
    · have eq := List.mem_singleton.mp h
      exact Or.inr (congrArg Edge.event eq)
  · subst p
    rcases List.mem_append.mp hep with h | h
    · exact Or.inl (fromParent h)
    · have eq := List.mem_singleton.mp h
      exact Or.inr (congrArg Edge.event eq)
  · exact Or.inl ⟨p, h, hep⟩

theorem coherent_mint {live : Live} {parent : Path} {event : Event}
    (hc : Coherent live) (hp : parent = [] ∨ parent ∈ live)
    (hf : Fresh live event.site) : Coherent (mint live parent event) := by
  intro e f he hfo hs
  rcases mint_occurs hp he with he | he <;> rcases mint_occurs hp hfo with hfo | hfo
  · exact hc e f he hfo hs
  · exact False.elim (hf e he (hs.trans (congrArg Event.site hfo)))
  · exact False.elim (hf f hfo (hs.symm.trans (congrArg Event.site he)))
  · exact he.trans hfo.symm

theorem reachable_coherent {root : Footprint} {live : Live}
    (hr : Reachable root true live) : Coherent live := by
  induction hr with
  | empty =>
    intro e f he
    obtain ⟨p, hp, _⟩ := he
    simp at hp
  | retain _ hsub ih =>
    intro e f he hf hs
    obtain ⟨p, hp, hep⟩ := he
    obtain ⟨q, hq, hfq⟩ := hf
    rcases hsub p hp with ep | hp'
    · simp [ep] at hep
    rcases hsub q hq with eq | hq'
    · simp [eq] at hfq
    exact ih e f ⟨p, hp', hep⟩ ⟨q, hq', hfq⟩ hs
  | execute _ _ hp _ hf ih =>
    exact coherent_mint ih hp (hf rfl)

theorem reachable_valid {root : Footprint} {guarded : Bool} {live : Live}
    (hr : Reachable root guarded live) : ∀ p ∈ live, Valid root p := by
  induction hr with
  | empty => simp
  | retain _ hsub ih =>
    intro p hp
    rcases hsub p hp with h | h
    · simp [h, Valid]
    · exact ih p h
  | @execute old parent event _ hp hi _ ih =>
    have vp : Valid root parent := by
      rcases hp with h | h
      · simp [h, Valid]
      · exact ih _ h
    intro p h
    simp only [mint, List.mem_cons] at h
    rcases h with h | h | h
    · subst p
      exact valid_snoc vp hi
    · subst p
      exact valid_snoc vp hi
    · exact ih p h

-- The separation theorem only needs coherence; the following reachable
-- corollary obtains coherence from the refusal invariant rather than assuming it.
theorem checker_sound {root : Footprint} {live : Live} {p q : Path}
    (hc : Coherent live) (hp : p ∈ live) (hq : q ∈ live)
    (hd : disjoint_partitions (keys p) (keys q) = true) :
    Separate (denote root p) (denote root q) := by
  obtain ⟨e, he, f, hf, hk, hs⟩ := checker_witness hd
  have same := hc e f ⟨p, hp, he⟩ ⟨q, hq, hf⟩ hs
  have opposite : e.side ≠ f.side := by
    intro h
    apply hk
    simp [Edge.key, same, h]
  intro c cp cq
  have ce := denote_member he c cp
  have cf := denote_member hf c cq
  change e.event.split.child e.side c at ce
  change f.event.split.child f.side c at cf
  rw [← same] at cf
  exact children_separate e.event.split opposite c ce cf

theorem reachable_sound {root : Footprint} {live : Live} {p q : Path}
    (hr : Reachable root true live) (hp : p ∈ live) (hq : q ∈ live)
    (hd : disjoint_partitions (keys p) (keys q) = true) :
    Separate (denote root p) (denote root q) :=
  checker_sound (reachable_coherent hr) hp hq hd

theorem key_side {e f : Edge} (h : e.key = f.key) : e.side = f.side := by
  have he := congrArg Prod.snd h
  cases he₁ : e.side <;> cases he₂ : f.side <;>
    simp [Edge.key, he₁, he₂] at he ⊢

-- This is identity of the child at the occurrence, not of all its descendants.
theorem unique_live_child {root : Footprint} {live : Live} {e f : Edge}
    (hr : Reachable root true live) (he : Occurs live e) (hf : Occurs live f)
    (hk : e.key = f.key) : e.cells = f.cells := by
  have same := reachable_coherent hr e f he hf (congrArg Prod.fst hk)
  simp [Edge.cells, same, key_side hk]

theorem unique_live_prefix {root : Footprint} {live : Live} {a b c d : Path}
    {e f : Edge} (hr : Reachable root true live)
    (hp : a ++ e :: b ∈ live) (hq : c ++ f :: d ∈ live)
    (hk : e.key = f.key) :
    denote root (a ++ [e]) = denote root (c ++ [f]) := by
  rw [valid_prefix_denotation (reachable_valid hr _ hp),
    valid_prefix_denotation (reachable_valid hr _ hq)]
  apply unique_live_child hr _ _ hk
  · exact ⟨_, hp, List.mem_append_right _ List.mem_cons_self⟩
  · exact ⟨_, hq, List.mem_append_right _ List.mem_cons_self⟩

end SplitPartitions
