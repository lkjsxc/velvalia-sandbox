import SpatialPaths

namespace PairTransport

open SplitPartitions SpatialPaths

structure Input where
  parameter : Nat
  fields : Fields
  deriving DecidableEq

-- Inputs and output holders are already resolved, well-typed mutable leaves.
structure Contract where
  input : Input
  left : Fields
  right : Fields
  deriving DecidableEq

def Contract.valid (c : Contract) : Bool := decide (c.left ≠ c.right)

/-- A typed separated declaration has exactly two output leaves. Each has the
    same one selected input, including its field path. -/
def declare (marked : List (Fields × Input)) : Option Contract :=
  match marked with
  | [(l, i), (r, j)] =>
    let c : Contract := ⟨i, l, r⟩
    if i == j && c.valid then some c else none
  | _ => none

structure Source where
  owner : Nat
  fields : Fields
  path : Path

abbrev Loans := List (Fields × List Source)

def fromInput (input : Input) (s : Source) : Bool :=
  s.owner == input.parameter && hasPrefix input.fields s.fields

def different (a b : Source) : Bool :=
  separated a.fields b.fields || disjoint_partitions (keys a.path) (keys b.path)

def pairAccepted (input : Input) (left right : List Source) : Bool :=
  !left.isEmpty && !right.isEmpty && left.all (fromInput input) &&
    right.all (fromInput input) && left.all (fun a => right.all (different a))

-- The kernel loan map already enforces uniqueness of a holder. The explicit
-- singleton match below checks the same premise in this list representation.
def leaves (c : Contract) (loans : Loans) : Option (List Source × List Source) :=
  match loans.filter (fun loan => loan.1 == c.left),
      loans.filter (fun loan => loan.1 == c.right) with
  | [(_, left)], [(_, right)] => some (left, right)
  | _, _ => none

def admitted (c : Contract) (loans : Loans) : Bool :=
  c.valid && ((leaves c loans).map fun (l, r) => pairAccepted c.input l r).getD false

def cells (root : Footprint) (coordinates : Cell → Fields) (s : Source) : Footprint :=
  fun cell => denote root s.path cell ∧ hasPrefix s.fields (coordinates cell) = true

theorem returned_sound {root : Footprint} {live : Live} {c : Contract} {loans : Loans}
    (reachable : Reachable root true live) (inventory : ∀ entry ∈ loans, ∀ s ∈ entry.2, s.path ∈ live)
    (accepted : admitted c loans = true) (coordinates : Cell → Fields) :
    ∃ left right, leaves c loans = some (left, right) ∧
      (c.left, left) ∈ loans ∧ (c.right, right) ∈ loans ∧
      left ≠ [] ∧ right ≠ [] ∧
      (∀ a ∈ left, fromInput c.input a = true) ∧
      (∀ b ∈ right, fromInput c.input b = true) ∧
      (∀ a ∈ left, ∀ b ∈ right, Separate (cells root coordinates a) (cells root coordinates b)) := by
  simp only [admitted, Bool.and_eq_true] at accepted
  have ⟨_, accepted⟩ := accepted
  generalize hl : loans.filter (fun loan => loan.1 == c.left) = leftRows
  generalize hr : loans.filter (fun loan => loan.1 == c.right) = rightRows
  have pair := accepted
  simp only [leaves, hl, hr] at pair
  obtain _ | ⟨⟨l, left⟩, _ | ⟨_, _⟩⟩ := leftRows <;>
    obtain _ | ⟨⟨r, right⟩, _ | ⟨_, _⟩⟩ := rightRows <;> try contradiction
  have rowL := List.mem_filter.mp (hl ▸ List.mem_singleton_self (l, left))
  have rowR := List.mem_filter.mp (hr ▸ List.mem_singleton_self (r, right))
  have eqL : l = c.left := by simpa using rowL.2
  have eqR : r = c.right := by simpa using rowR.2
  simp only [Option.map, Option.getD, pairAccepted, Bool.and_eq_true, Bool.not_eq_true',
    List.isEmpty_eq_false_iff, List.all_eq_true] at pair
  obtain ⟨⟨⟨⟨nonemptyL, nonemptyR⟩, fromL⟩, fromR⟩, cross⟩ := pair
  refine ⟨left, right, by simp [leaves, hl, hr], eqL ▸ rowL.1, eqR ▸ rowR.1,
    nonemptyL, nonemptyR, fromL, fromR, ?_⟩
  intro a ha b hb cell hca hcb
  have apart := cross a ha b hb
  simp only [different, Bool.or_eq_true] at apart
  rcases apart with fieldApart | partitionApart
  · exact separated_sound fieldApart hca.2 hcb.2
  · exact reachable_sound reachable (inventory (l, left) rowL.1 a ha)
      (inventory (r, right) rowR.1 b hb) partitionApart cell hca.1 hcb.1

-- Each returned child is inside the mapped actual prefix, with separation
-- obtained by checking the callee at its normal return.
def returnedSplit (root : Footprint) (parent : Path) (left right : Footprint)
    (hl : Within left (denote root parent)) (hr : Within right (denote root parent))
    (apart : Separate left right) : Split :=
  ⟨denote root parent, left, right, hl, hr, apart⟩

theorem checked_return_split {root : Footprint} {live : Live} {c : Contract} {loans : Loans}
    {left right : List Source} {a b : Source} (coordinates : Cell → Fields) (parent : Path)
    (reachable : Reachable root true live) (inventory : ∀ entry ∈ loans, ∀ s ∈ entry.2, s.path ∈ live)
    (accepted : admitted c loans = true) (selected : leaves c loans = some (left, right))
    (ha : a ∈ left) (hb : b ∈ right)
    (mapLeft : Within (cells root coordinates a) (denote root parent))
    (mapRight : Within (cells root coordinates b) (denote root parent)) :
    ∃ split : Split, split.input = denote root parent ∧
      split.left = cells root coordinates a ∧ split.right = cells root coordinates b := by
  obtain ⟨l, r, found, _, _, _, _, _, _, apart⟩ :=
    returned_sound reachable inventory accepted coordinates
  rw [selected] at found
  cases found
  exact ⟨returnedSplit root parent _ _ mapLeft mapRight (apart a ha b hb), rfl, rfl, rfl⟩

def siteFree (live : Live) (site : Nat) : Bool :=
  live.all (fun path => path.all (fun e => e.event.site != site))

theorem siteFree_fresh {live : Live} {site : Nat} (free : siteFree live site = true) :
    Fresh live site := by
  intro e ⟨p, hp, he⟩
  simp only [siteFree, List.all_eq_true] at free
  simpa using free p hp e he

-- Loan holders and scoped effects both retain older dynamic incarnations.
def instantiate (loans effects : Live) (parent : Path) (event : Event) : Option Live :=
  let live := loans ++ effects
  if siteFree live event.site then some (mint live parent event) else none

theorem call_mints_children {root : Footprint} {loans effects : Live} {parent : Path}
    {event : Event} {next : Live} (h : instantiate loans effects parent event = some next)
    (reachable : Reachable root true (loans ++ effects))
    (mapped : parent = [] ∨ parent ∈ loans ++ effects)
    (inside : Within event.split.input (denote root parent)) :
    next = (parent ++ [⟨event, false⟩]) :: (parent ++ [⟨event, true⟩]) :: (loans ++ effects) ∧
    Reachable root true next ∧
    Separate (denote root (parent ++ [⟨event, false⟩]))
      (denote root (parent ++ [⟨event, true⟩])) := by
  simp only [instantiate] at h
  split at h
  next free =>
    cases h
    refine ⟨rfl, .execute event reachable mapped inside (fun _ => siteFree_fresh free), ?_⟩
    intro cell hl hr
    exact event.split.separate cell (denote_member (e := ⟨event, false⟩) (by simp) cell hl)
      (denote_member (e := ⟨event, true⟩) (by simp) cell hr)
  next => contradiction

end PairTransport
