import SpatialPaths

namespace WriteInvalidation

open SpatialPaths

inductive Root where
  | local (slot : Nat)
  | input (slot : Nat)
  | static
  deriving DecidableEq

/-- Storage regions keep a stable field prefix. Unresolved indexing and other
    non-field suffixes widen to the enclosing stable prefix. A descriptor
    belongs to its own storage even when reading it accesses another root. -/
structure Region where
  root : Root
  fields : Fields
  deriving DecidableEq

def Region.covers (region cell : Region) : Bool :=
  region.root == cell.root && hasPrefix region.fields cell.fields

def Region.overlaps (lhs rhs : Region) : Bool :=
  lhs.root == rhs.root && !separated lhs.fields rhs.fields

theorem overlap_of_covers {lhs rhs cell : Region} (left : lhs.covers cell = true)
    (right : rhs.covers cell = true) : lhs.overlaps rhs = true := by
  rcases Bool.and_eq_true_iff.mp left with ⟨leftRoot, leftPath⟩
  rcases Bool.and_eq_true_iff.mp right with ⟨rightRoot, rightPath⟩
  have same : lhs.root = rhs.root := (beq_iff_eq.mp leftRoot).trans (beq_iff_eq.mp rightRoot).symm
  have aligned : separated lhs.fields rhs.fields = false := by
    cases h : separated lhs.fields rhs.fields
    · rfl
    · exact False.elim (separated_sound h leftPath rightPath)
  simp [Region.overlaps, same, aligned]

structure Fact where
  key : Nat
  dependencies : List Region
  deriving DecidableEq

def invalidates (writes : List Region) (fact : Fact) : Bool :=
  writes.any (fun write => fact.dependencies.any (write.overlaps ·))

def retain (writes : List Region) (facts : List Fact) : List Fact :=
  facts.filter (fun fact => !invalidates writes fact)

theorem overlapping_dependency_killed {writes : List Region} {facts : List Fact} {fact : Fact}
    {write dependency : Region} (written : write ∈ writes)
    (depends : dependency ∈ fact.dependencies) (overlap : write.overlaps dependency = true) :
    fact ∉ retain writes facts := by
  have killed : invalidates writes fact = true :=
    List.any_eq_true.mpr ⟨write, written, List.any_eq_true.mpr ⟨dependency, depends, overlap⟩⟩
  simp [retain, killed]

theorem written_cell_kills {writes : List Region} {facts : List Fact} {fact : Fact}
    {write dependency cell : Region} (written : write ∈ writes)
    (depends : dependency ∈ fact.dependencies) (writeCovers : write.covers cell = true)
    (depCovers : dependency.covers cell = true) : fact ∉ retain writes facts :=
  overlapping_dependency_killed written depends (overlap_of_covers writeCovers depCovers)

structure Bound where
  region : Region
  exact : Bool
  deriving DecidableEq

/-- Project only from an exact base. The production summary truncates paths at
    its representation limit. Truncation widens the result. -/
def Bound.project (bound : Bound) (suffix : Fields) : Region :=
  if bound.exact then ⟨bound.region.root, bound.region.fields ++ suffix⟩ else bound.region

structure Loan where
  holder : Region
  origins : List Bound
  deriving DecidableEq

abbrev Inventory := List Loan

/-- Inventory keys include the aggregate's full descriptor place. Alternatives
    from a checked join all contribute effects. The origin list is the resolved
    inventory supplied by the checked loan analysis. -/
def referents (inventory : Inventory) (holder : Region) : List Bound :=
  (inventory.filter (fun loan => loan.holder == holder)).flatMap (·.origins)

theorem referent_included {inventory : Inventory} {loan : Loan} {holder : Region} {origin : Bound}
    (present : loan ∈ inventory) (selected : loan.holder = holder) (source : origin ∈ loan.origins) :
    origin ∈ referents inventory holder :=
  List.mem_flatMap.mpr ⟨loan, List.mem_filter.mpr ⟨present, by simp [selected]⟩, source⟩

inductive Place where
  | storage (region : Region)
  | through (holder : Region) (suffix : Fields)
  deriving DecidableEq

def placeWrites (inventory : Inventory) : Place → List Region
  | .storage region => [region]
  | .through holder suffix => (referents inventory holder).map (Bound.project · suffix)

theorem through_loan_kills {inventory : Inventory} {loan : Loan} {origin : Bound}
    {holder dependency cell : Region} {suffix : Fields} {facts : List Fact} {fact : Fact}
    (present : loan ∈ inventory) (selected : loan.holder = holder) (source : origin ∈ loan.origins)
    (depends : dependency ∈ fact.dependencies) (writes : (origin.project suffix).covers cell = true)
    (reads : dependency.covers cell = true) :
    fact ∉ retain (placeWrites inventory (.through holder suffix)) facts :=
  written_cell_kills (List.mem_map.mpr ⟨origin, referent_included present selected source, rfl⟩)
    depends writes reads

/-- An index versus a slice length reads both the index and the descriptor.
    Element writes and descriptor replacement are separate operations. -/
def lengthBound (key : Nat) (index descriptor : Region) : Fact :=
  ⟨key, [index, descriptor]⟩

theorem descriptor_replacement_kills (inventory : Inventory) (facts : List Fact) (key : Nat)
    (index descriptor : Region) :
    lengthBound key index descriptor ∉ retain (placeWrites inventory (.storage descriptor)) facts := by
  have prefixSelf (fields : Fields) : hasPrefix fields fields = true := by
    induction fields with
    | nil => rfl
    | cons field rest ih => simp [hasPrefix, ih]
  have self : descriptor.covers descriptor = true := by
    simp [Region.covers, prefixSelf]
  exact written_cell_kills (write := descriptor) (dependency := descriptor)
    (by simp [placeWrites]) (by simp [lengthBound]) self self

inductive EffectKind where
  | write | extract | escape
  deriving DecidableEq

/-- A checked summary names a parameter, a reference leaf in that parameter,
    and a stable path within its referent. The summary table is keyed by the
    resolved function identity, in the same index space as the IR call. -/
structure Effect where
  parameter : Nat
  leaf : Fields
  path : Fields
  kind : EffectKind
  deriving DecidableEq

abbrev Summary := List Effect

structure Call where
  callee : Nat
  arguments : List Nat
  deriving DecidableEq

def effectWrites (inventory : Inventory) (call : Call) (effect : Effect) : Option (List Region) := do
  if effect.kind = .escape then return []
  let actual ← call.arguments[effect.parameter]?
  let origins := referents inventory ⟨.local actual, effect.leaf⟩
  if origins.isEmpty then none else some (origins.map (Bound.project · effect.path))

/-- Missing selected summary or missing binding of a writing effect refuses the
    transfer. A checked empty summary is a valid result. -/
def callWrites (summaries : List Summary) (inventory : Inventory) (call : Call) :
    Option (List Region) := do
  let summary ← summaries[call.callee]?
  return (← summary.mapM (effectWrites inventory call)).flatten

private theorem mapM_preserves_member {f : α → Option (List β)} {xs : List α}
    {ys : List (List β)} {x : α} {row : List β} (mapped : xs.mapM f = some ys)
    (selected : x ∈ xs) (bound : f x = some row) : row ∈ ys := by
  induction xs generalizing ys with
  | nil => simp at selected
  | cons head tail ih =>
    cases h : f head with
    | none => simp [List.mapM_cons, h] at mapped
    | some first =>
      cases t : tail.mapM f with
      | none => simp [List.mapM_cons, h, t] at mapped
      | some rest =>
        simp [List.mapM_cons, h, t] at mapped
        subst ys
        rcases List.mem_cons.mp selected with rfl | member
        · exact List.mem_cons.mpr (Or.inl (Option.some.inj (bound.symm.trans h)))
        · exact List.mem_cons_of_mem _ (ih t member)

theorem selected_effect_included {summaries : List Summary} {inventory : Inventory} {call : Call}
    {effects : Summary} {effect : Effect} {footprint writes : List Region} {region : Region}
    (selected : summaries[call.callee]? = some effects) (effectMember : effect ∈ effects)
    (bound : effectWrites inventory call effect = some footprint) (written : region ∈ footprint)
    (computed : callWrites summaries inventory call = some writes) : region ∈ writes := by
  simp only [callWrites, selected, Option.bind_some] at computed
  cases mapped : effects.mapM (effectWrites inventory call) with
  | none => simp [mapped] at computed
  | some rows =>
    simp [mapped] at computed
    subst writes
    exact List.mem_flatten.mpr ⟨footprint, mapM_preserves_member mapped effectMember bound, written⟩

theorem selected_call_kills {summaries : List Summary} {inventory : Inventory} {call : Call}
    {effects : Summary} {effect : Effect} {writes : List Region} {loan : Loan} {origin : Bound}
    {actual : Nat} {dependency cell : Region} {facts : List Fact} {fact : Fact}
    (selected : summaries[call.callee]? = some effects) (effectMember : effect ∈ effects)
    (memory : effect.kind ≠ .escape) (argument : call.arguments[effect.parameter]? = some actual)
    (loanMember : loan ∈ inventory) (holder : loan.holder = ⟨.local actual, effect.leaf⟩)
    (source : origin ∈ loan.origins) (computed : callWrites summaries inventory call = some writes)
    (depends : dependency ∈ fact.dependencies)
    (writesCell : (origin.project effect.path).covers cell = true)
    (readsCell : dependency.covers cell = true) :
    fact ∉ retain writes facts := by
  let origins := referents inventory ⟨.local actual, effect.leaf⟩
  have included : origin ∈ origins := referent_included loanMember holder source
  have nonempty : origins ≠ [] := by
    intro empty
    simp [empty] at included
  have bound : effectWrites inventory call effect = some (origins.map (Bound.project · effect.path)) := by
    simpa [effectWrites, memory, argument, origins] using nonempty
  have written : origin.project effect.path ∈ origins.map (Bound.project · effect.path) :=
    List.mem_map.mpr ⟨origin, included, rfl⟩
  exact written_cell_kills (selected_effect_included selected effectMember bound written computed)
    depends writesCell readsCell

end WriteInvalidation
