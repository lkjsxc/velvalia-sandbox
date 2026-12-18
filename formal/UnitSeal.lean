import Init

/-! The access pass runs on typed instruction shapes in every locally defined body.
The unit argument and sealed import bindings come from admission, outside instruction
syntax. A place may cross any number of unsealed wrappers before a sealed field. -/
namespace UnitSeal

structure Nominal where
  principal : String
  slot : Nat
  deriving DecidableEq, Repr

/-- A proven import may be reexported or renumbered. Its original nominal survives both. -/
inductive Seal
  | openType
  | local (members : List Nat)
  | imported (origin : Nominal)
  deriving DecidableEq, Repr

inductive Shape
  | leaf
  | ref (to : Nat)
  | box (to : Nat)
  | guard (reference payload : Nat)
  | edges (children : List Nat)
  | sequence (element : Nat)
  | record (fields : List Nat)
  | sum (variants : List (List Nat))
  deriving DecidableEq, Repr

structure Decl where
  shape : Shape
  authority : Seal := .openType
  deriving DecidableEq, Repr

structure Scope where
  principal : String
  types : List Decl
  deriving Repr

def Scope.owner (s : Scope) (ty : Nat) : Option Nominal := do
  match (← s.types[ty]?).authority with
  | .openType => none
  | .local _ => some ⟨s.principal, ty⟩
  | .imported origin => some origin

inductive Segment
  | deref | index | field (k : Nat) | variantField (tag k : Nat)
  deriving DecidableEq, Repr

def Segment.opens : Segment → Bool
  | .field _ | .variantField _ _ => true
  | .deref | .index => false

def child (s : Scope) (ty : Nat) (seg : Segment) : Option Nat := do
  match (← s.types[ty]?).shape, seg with
  | .record fs, .field i => fs[i]?
  | .sum vs, .variantField t i => (← vs[t]?)[i]?
  | .ref n, .deref | .box n, .deref | .guard _ n, .deref | .sequence n, .index => some n
  | _, _ => none

/-- The starting type is resolved from the function's local table. -/
structure Place where
  root : Nat
  steps : List Segment
  deriving DecidableEq, Repr

inductive Action
  | construct | project | borrow | destructure | matchTag | initialize | intrinsic | contract
  deriving DecidableEq, Repr

structure Use where
  action : Action
  ty : Nat
  deriving DecidableEq, Repr

/-- Compute the type at the end of a path and every representation crossed.
Deref and index traverse the wrapper without opening the referent or element. -/
def walk (s : Scope) (why : Action) (ty : Nat) : List Segment → Option (Nat × List Use)
  | [] => some (ty, [])
  | seg :: tail => do
    let next ← child s ty seg
    let (endTy, rest) ← walk s why next tail
    return (endTy, if seg.opens then ⟨why,ty⟩ :: rest else rest)

/-- Independent statement of what it means to enter a field at some depth. -/
inductive Enters (s : Scope) : Nat → List Segment → Nat → Prop
  | here {ty seg tail} (member : seg.opens = true) : Enters s ty (seg :: tail) ty
  | later {ty seg tail next target} (edge : child s ty seg = some next)
      (below : Enters s next tail target) : Enters s ty (seg :: tail) target

theorem walk_covers {s : Scope} {why : Action} {ty target endTy : Nat}
    {path : List Segment} {uses : List Use} (e : Enters s ty path target)
    (ran : walk s why ty path = some (endTy,uses)) : ⟨why,target⟩ ∈ uses := by
  induction e generalizing endTy uses with
  | @here ty seg tail opened =>
    cases h₁ : child s ty seg with
    | none => simp [walk, h₁] at ran
    | some next =>
      cases h₂ : walk s why next tail with
      | none => simp [walk, h₁, h₂] at ran
      | some q =>
        obtain ⟨last, rest⟩ := q
        simp [walk, h₁, h₂, opened] at ran
        simp [← ran.2]
  | @later ty seg tail next target edge e ih =>
    cases h₂ : walk s why next tail with
    | none => simp [walk, edge, h₂] at ran
    | some q =>
      obtain ⟨last,rest⟩ := q
      have mem := ih h₂
      cases opened : seg.opens <;> simp [walk, edge, h₂, opened] at ran <;> simp [← ran.2, mem]

def Shape.children : Shape → List Nat
  | .leaf => []
  | .ref n | .box n | .sequence n | .guard n _ => [n]
  | .record fs | .edges fs => fs
  | .sum vs => vs.flatten

def children (s : Scope) (ty : Nat) : List Nat :=
  (s.types[ty]?.map (·.shape.children)).getD []

inductive Reaches (s : Scope) (root : Nat) : Nat → Prop
  | root : Reaches s root root
  | child {a b} (parent : Reaches s root a) (edge : b ∈ children s a) : Reaches s root b

/-- Finite saturation of the declared type graph, including cycles. The postcondition
is checked so membership covers arbitrary-length paths, independent of iteration order. -/
def footprint (s : Scope) (root : Nat) : Option (List Nat) := do
  let seen := (List.range s.types.length).foldl (fun known _ =>
    (known ++ known.flatMap (children s)).eraseDups) [root]
  if seen.contains root && seen.all (fun n => (children s n).all seen.contains) then some seen else none

private theorem footprint_covers (ran : footprint s root = some found)
    (reach : Reaches s root target) : target ∈ found := by
  unfold footprint at ran
  dsimp only at ran
  split at ran
  · rename_i h
    simp at ran
    obtain rfl := ran
    simp only [Bool.and_eq_true, List.contains_iff_mem, List.all_eq_true] at h
    induction reach with
    | root => exact h.1
    | child _ edge ih => exact h.2 _ ih _ edge
  · contradiction

/-- `whole` covers moves/copies of complete values, calls and other instructions
that have no seal guard. The ordinary checker validates their distinct signatures.
`inspect` checks the declared descendants of an image or intrinsic destination.
`outer` checks just the optional envelope produced by pop or guard acquisition. -/
inductive Op
  | whole
  | construct (ty : Nat)
  | place (why : Action) (p : Place)
  | tag (p : Place)
  | outer (why : Action) (ty : Nat)
  | inspect (why : Action) (root : Nat)
  deriving DecidableEq, Repr

/-- Tag tests accept either an enum or a reference to an enum. -/
def tagType (s : Scope) (ty : Nat) : Option Nat := do
  match (← s.types[ty]?).shape with | .ref n => some n | _ => some ty

def requirements (s : Scope) : Op → Option (List Use)
  | .whole => some []
  | .construct ty => some [⟨.construct,ty⟩]
  | .place why p => return (← walk s why p.root p.steps).2
  | .tag p => do
    let (result, uses) ← walk s .project p.root p.steps
    return ⟨.matchTag, ← tagType s result⟩ :: uses
  | .outer why ty => some [⟨why,ty⟩]
  | .inspect why root => return (← footprint s root).map fun t => ⟨why,t⟩

/-- A row's semantic access, independent of acceptance or the chosen principal. -/
inductive Accesses (s : Scope) : Op → Use → Prop
  | construct (ty) : Accesses s (.construct ty) ⟨.construct,ty⟩
  | place {why p ty} (via : Enters s p.root p.steps ty) : Accesses s (.place why p) ⟨why,ty⟩
  | tagField {p ty} (via : Enters s p.root p.steps ty) : Accesses s (.tag p) ⟨.project,ty⟩
  | tag {p t used ty} (ran : walk s .project p.root p.steps = some (t,used))
      (enumAt : tagType s t = some ty) : Accesses s (.tag p) ⟨.matchTag,ty⟩
  | outer {why ty} : Accesses s (.outer why ty) ⟨why,ty⟩
  | inspect {why root ty} (reach : Reaches s root ty) : Accesses s (.inspect why root) ⟨why,ty⟩

private theorem covered {s : Scope} {op : Op} {u : Use} {us : List Use}
    (a : Accesses s op u) (r : requirements s op = some us) : u ∈ us := by
  cases a with
  | construct ty => simp [requirements] at r; simp [← r]
  | @place why p ty e =>
    cases h : walk s why p.root p.steps with
    | none => simp [requirements, h] at r
    | some q =>
      obtain ⟨last, rest⟩ := q
      have eq : rest = us := by simpa [requirements,h] using r
      exact eq ▸ walk_covers e h
  | @tagField p ty e =>
    cases h : walk s .project p.root p.steps with
    | none => simp [requirements, h] at r
    | some q =>
      obtain ⟨last, rest⟩ := q
      cases k : tagType s last with
      | none => simp [requirements,h,k] at r
      | some n =>
        simp [requirements,h,k] at r
        simp [← r, walk_covers e h]
  | tag ran enumAt => simp [requirements,ran,enumAt] at r; simp [← r]
  | outer => simp [requirements] at r; simp [← r]
  | @inspect why root ty reach =>
    cases h : footprint s root with
    | none => simp [requirements,h] at r
    | some ns =>
      simp [requirements,h] at r
      simp [← r, footprint_covers h reach]

def permitted (s : Scope) (selected : Nat) (u : Use) : Bool :=
  match s.types[u.ty]? with
  | some ⟨_,.local members⟩ => members.contains selected
  | some ⟨_,.imported _⟩ => false
  | some ⟨_,.openType⟩ => true
  | none => false

def admitRow (s : Scope) (selected : Nat) (op : Op) : Bool :=
  match requirements s op with | none => false | some us => us.all (permitted s selected)

structure Site where
  function : Nat
  ordinal : Nat
  token : String
  deriving DecidableEq, Repr

structure Row where
  atSite : Site
  op : Op
  deriving DecidableEq, Repr

structure CheckedBody where
  definition : Nat
  rows : List Row
  deriving Repr

structure UnitView where
  scope : Scope
  definitions : List CheckedBody
  deriving Repr

/-- Imported signature stubs have no admitted body here. Every definition occurs
in its own originating unit view, including definitions reachable by indirect calls. -/
def admitUnit (u : UnitView) : Bool :=
  u.definitions.all fun f =>
    f.rows.all fun r => admitRow u.scope f.definition r.op

def admitImage (units : List UnitView) : Bool := units.all admitUnit

/-- Each retained unit contributes the exact view for which the fresh checker
or its authenticated receipt supplies admission. No client is checked in the
provider's scope at link time. Binding a receipt to that view is a trust boundary. -/
inductive Linked : List UnitView → Prop
  | empty : Linked []
  | add (previous : Linked rest) (checked : admitUnit u = true) : Linked (u :: rest)

theorem linked_admitted (link : Linked units) : admitImage units = true := by
  induction link with
  | empty => rfl
  | add _ checked ih => exact Bool.and_eq_true_iff.mpr ⟨checked,ih⟩

theorem member_only {units : List UnitView} (admitted : admitImage units = true)
    {u : UnitView} (unitIn : u ∈ units) {f : CheckedBody} (bodyIn : f ∈ u.definitions)
    {r : Row} (rowIn : r ∈ f.rows) {a : Use} (access : Accesses u.scope r.op a)
    {decl : Nominal} (sealedAt : u.scope.owner a.ty = some decl) :
    u.scope.principal = decl.principal ∧
      ∃ shape members, u.scope.types[a.ty]? = some ⟨shape,.local members⟩ ∧ f.definition ∈ members := by
  have ok := List.all_eq_true.mp (List.all_eq_true.mp
    (List.all_eq_true.mp admitted u unitIn) f bodyIn) r rowIn
  cases h : requirements u.scope r.op with
  | none => simp [admitRow, h] at ok
  | some uses =>
    have all : uses.all (permitted u.scope f.definition) = true := by simpa [admitRow,h] using ok
    have permit := List.all_eq_true.mp all a (covered access h)
    cases t : u.scope.types[a.ty]? with
    | none => simp [permitted,t] at permit
    | some d =>
      cases d with
      | mk shape auth =>
        cases auth with
        | openType => simp [Scope.owner,t] at sealedAt
        | «local» members =>
          simp [Scope.owner,t] at sealedAt
          exact ⟨congrArg Nominal.principal sealedAt, shape, members, rfl,
            by simpa [permitted,t] using permit⟩
        | imported _ => simp [permitted,t] at permit

theorem linked_forbids_foreign (link : Linked units) (unitIn : u ∈ units)
    (bodyIn : f ∈ u.definitions) (rowIn : r ∈ f.rows) (sealedAt : u.scope.owner a.ty = some decl)
    (foreign : u.scope.principal ≠ decl.principal) : ¬ Accesses u.scope r.op a := by
  intro accessed
  exact foreign (member_only (linked_admitted link) unitIn bodyIn rowIn accessed sealedAt).1

theorem linked_forbids_nonmember (link : Linked units) (unitIn : u ∈ units)
    (bodyIn : f ∈ u.definitions) (rowIn : r ∈ f.rows)
    (sealedAt : u.scope.owner a.ty = some decl)
    (excluded : ∀ shape members, u.scope.types[a.ty]? = some ⟨shape,.local members⟩ →
      f.definition ∉ members) : ¬ Accesses u.scope r.op a := by
  intro accessed
  obtain ⟨_,shape,members,defined,member⟩ :=
    member_only (linked_admitted link) unitIn bodyIn rowIn accessed sealedAt
  exact excluded shape members defined member

#print axioms walk_covers
#print axioms member_only
#print axioms linked_forbids_nonmember
#print axioms linked_forbids_foreign
end UnitSeal
