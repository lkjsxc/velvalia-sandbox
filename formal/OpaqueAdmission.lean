import UnitSeal

/-! Transfer the concrete representation-access judgment across a private edit.
The IR uses the same local slots after rebinding. An erased declaration may have
arbitrary fields. The access theorem therefore also applies when the production
receipt conservatively keeps extra fields to protect other checker judgments. -/
namespace OpaqueAdmission
open UnitSeal

def erase (client : String) (d : Decl) : Decl :=
  match d.authority with
  | .imported owner =>
    if owner.principal == client then d
    else match d.shape with
      | .record _ => { d with shape := .record [] }
      | .sum _ => { d with shape := .sum [] }
      | _ => d
  | _ => d

def project (s : Scope) : Scope := {s with types := s.types.map (erase s.principal)}

private structure Agreement (s t : Scope) (selected : Nat) : Prop where
  length : s.types.length = t.types.length
  permit (u : Use) : permitted s selected u = permitted t selected u
  step (why ty seg) (ok : seg.opens = true → permitted s selected ⟨why,ty⟩ = true) :
    child s ty seg = child t ty seg
  descend (why ty) (ok : permitted s selected ⟨why,ty⟩ = true) : children s ty = children t ty
  tag (ty) : tagType s ty = tagType t ty

private theorem Agreement.symm (h : Agreement s t selected) : Agreement t s selected where
  length := h.length.symm
  permit u := (h.permit u).symm
  step why ty seg ok := (h.step why ty seg (fun o => (h.permit _).trans (ok o))).symm
  descend why ty ok := (h.descend why ty ((h.permit _).trans ok)).symm
  tag ty := (h.tag ty).symm

private theorem agrees_projection (s : Scope) : Agreement s (project s) selected := by
  constructor
  · simp [project]
  · intro u
    cases e : s.types[u.ty]? with
    | none => simp [permitted, project, e]
    | some d =>
      obtain ⟨sh,a⟩ := d
      cases a with
      | openType | «local» => simp [permitted, project, e, erase]
      | imported o =>
        cases h : (o.principal == s.principal) <;> cases sh <;>
          simp [permitted, project, e, erase, h]
  · intro why ty seg h
    cases e : s.types[ty]? with
    | none => simp [child, project, e]
    | some d =>
      obtain ⟨sh,a⟩ := d
      cases a with
      | openType | «local» => simp [child, project, e, erase]
      | imported o =>
        cases k : (o.principal == s.principal)
        · cases seg <;> cases sh <;> simp_all [child, project, e, erase, permitted, Segment.opens]
        · simp [child, project, e, erase, k]
  · intro why ty h
    cases e : s.types[ty]? with
    | none => simp [children, project, e]
    | some d =>
      obtain ⟨sh,a⟩ := d
      cases a with
      | openType | «local» => simp [children, project, e, erase]
      | imported o =>
        simp [permitted,e] at h
  · intro ty
    cases e : s.types[ty]? with
    | none => simp [tagType, project, e]
    | some d =>
      obtain ⟨sh,a⟩ := d
      cases a with
      | openType | «local» => simp [tagType, project, e, erase]
      | imported o =>
        cases h : (o.principal == s.principal) <;> cases sh <;> simp [tagType, project, e, erase,h]

private theorem walk_transfer (g : Agreement s t selected) {action ty path last uses}
    (ran : walk s action ty path = some (last,uses))
    (allowed : ∀ u ∈ uses, permitted s selected u = true) :
    walk t action ty path = some (last,uses) := by
  induction path generalizing ty uses with
  | nil => simpa only [walk] using ran
  | cons seg tail ih =>
    cases edge : child s ty seg with
    | none => simp [walk,edge] at ran
    | some n =>
      cases rest : walk s action n tail with
      | none => simp [walk,edge,rest] at ran
      | some p =>
        obtain ⟨out,us⟩ := p
        simp [walk,edge,rest] at ran
        obtain ⟨rfl,rfl⟩ := ran
        have childEq := g.step action ty seg (fun opened => allowed _ (by simp [opened]))
        have walked := ih rest (fun u mem => allowed _ (by cases seg.opens <;> simp [mem]))
        simp [walk,← childEq,edge,walked]

/-- Finite graph saturation in UnitSeal.footprint sees precisely the same frontier
on both sides of a successful inspection. Every node in the old frontier is
permitted, and all of its outgoing edges are consequently still known. -/
private def grow (s : Scope) (seen : List Nat) : List Nat :=
  (seen ++ seen.flatMap (children s)).eraseDups

private theorem grow_transfer (g : Agreement s t selected) (action : Action)
    {seen : List Nat} (permit : ∀ i ∈ seen, permitted s selected ⟨action,i⟩ = true) :
    grow s seen = grow t seen := by
  unfold grow
  congr 2
  induction seen with
  | nil => rfl
  | cons x xs ih =>
    simp only [List.flatMap_cons]
    rw [g.descend action x (permit x (by simp)), ih (fun i hi => permit i (by simp [hi]))]

private theorem eraseDups_sub {xs acc bound : List Nat}
    (input : ∀ i ∈ xs, i ∈ bound) (init : ∀ i ∈ acc, i ∈ bound) :
    ∀ i ∈ List.eraseDups.loop xs acc, i ∈ bound := by
  induction xs generalizing acc with
  | nil => simpa [List.eraseDups.loop] using init
  | cons x xs ih =>
    have tail : ∀ i ∈ xs, i ∈ bound := fun i h => input i (by simp [h])
    simp only [List.eraseDups.loop]
    split
    · exact ih tail init
    · apply ih tail
      intro i h
      rcases List.mem_cons.mp h with rfl | old
      · exact input i (by simp)
      · exact init i old

private theorem grow_in {seen bound : List Nat} (sub : ∀ i ∈ seen, i ∈ bound)
    (closed : ∀ i ∈ bound, ∀ j ∈ children s i, j ∈ bound) :
    ∀ i ∈ grow s seen, i ∈ bound := by
  apply eraseDups_sub (acc := [])
  · intro i mem
    simp only [List.mem_append, List.mem_flatMap] at mem
    rcases mem with a | ⟨j,hm,edge⟩
    · exact sub i a
    · exact closed j (sub j hm) i edge
  · simp

private theorem rounds_transfer (g : Agreement s t selected) (action : Action) {bound : List Nat}
    (permit : ∀ i ∈ bound, permitted s selected ⟨action,i⟩ = true)
    (closed : ∀ i ∈ bound, ∀ j ∈ children s i, j ∈ bound)
    {seen : List Nat} (sub : ∀ i ∈ seen, i ∈ bound) (rounds : List Nat) :
    rounds.foldl (fun known _ => grow s known) seen =
    rounds.foldl (fun known _ => grow t known) seen := by
  induction rounds generalizing seen with
  | nil => rfl
  | cons _ tail ih =>
    simp only [List.foldl_cons]
    rw [← grow_transfer g action (fun i hi => permit i (sub i hi))]
    exact ih (grow_in sub closed)

private theorem footprint_transfer (g : Agreement s t selected) {root found action}
    (ran : footprint s root = some found)
    (permit : ∀ i ∈ found, permitted s selected ⟨action,i⟩ = true) :
    footprint t root = some found := by
  let nodes := List.range s.types.length
  let seen := nodes.foldl (fun known _ => grow s known) [root]
  change (if seen.contains root && seen.all (fun n => (children s n).all seen.contains)
    then some seen else none) = some found at ran
  split at ran
  · rename_i ok
    have eq := Option.some.inj ran
    subst found
    obtain ⟨rootMem,closed⟩ : root ∈ seen ∧ (∀ i ∈ seen, ∀ j ∈ children s i, j ∈ seen) := by
      simpa only [Bool.and_eq_true, List.contains_iff_mem, List.all_eq_true] using ok
    have same := rounds_transfer g action permit closed (seen := [root])
      (fun i hi => (List.mem_singleton.mp hi) ▸ rootMem) nodes
    have ok' : seen.contains root && seen.all (fun n => (children t n).all seen.contains) := by
      simp only [Bool.and_eq_true, List.contains_iff_mem, List.all_eq_true]
      exact ⟨rootMem, fun i hi j hj => closed i hi j ((g.descend action i (permit i hi)).symm ▸ hj)⟩
    unfold footprint
    rw [← g.length]
    change (if (nodes.foldl (fun known _ => grow t known) [root]).contains root &&
      (nodes.foldl (fun known _ => grow t known) [root]).all (fun n =>
        (children t n).all (nodes.foldl (fun known _ => grow t known) [root]).contains)
      then some (nodes.foldl (fun known _ => grow t known) [root]) else none) = some seen
    rw [← same]
    exact if_pos ok'
  · contradiction

private theorem requirements_transfer (g : Agreement s t selected) {op uses}
    (ran : requirements s op = some uses) (ok : ∀ u ∈ uses, permitted s selected u = true) :
    requirements t op = some uses := by
  cases op with
  | whole | construct | outer => exact ran
  | place action p =>
    cases w : walk s action p.root p.steps with
    | none => simp [requirements,w] at ran
    | some pair =>
      obtain ⟨last,us⟩ := pair
      have h : us = uses := by simpa [requirements,w] using ran
      subst uses
      simp [requirements,walk_transfer g w ok]
  | tag p =>
    cases w : walk s .project p.root p.steps with
    | none => simp [requirements,w] at ran
    | some pair =>
      obtain ⟨last,us⟩ := pair
      cases tag : tagType s last with
      | none => simp [requirements,w,tag] at ran
      | some n =>
        have h : ⟨.matchTag,n⟩ :: us = uses := by simpa [requirements,w,tag] using ran
        subst uses
        have w' := walk_transfer g w (fun u hu => ok u (by simp [hu]))
        simp [requirements,w',← g.tag,tag]
  | inspect action root =>
    cases h : footprint s root with
    | none => simp [requirements,h] at ran
    | some ns =>
      have eq : ns.map (fun n => (⟨action,n⟩ : Use)) = uses := by simpa [requirements,h] using ran
      subst uses
      have ran' := footprint_transfer g h (action := action) (fun i hi => ok _ (List.mem_map_of_mem hi))
      simp [requirements,ran']

private theorem admit_transfer (g : Agreement s t selected) (ok : admitRow s selected op = true) :
    admitRow t selected op = true := by
  cases ran : requirements s op with
  | none => simp [admitRow,ran] at ok
  | some us =>
    have permit : us.all (permitted s selected) = true := by simpa [admitRow,ran] using ok
    have r := requirements_transfer g ran (List.all_eq_true.mp permit)
    simpa only [admitRow,r] using
      (List.all_eq_true.mpr (fun u h => (g.permit u) ▸ List.all_eq_true.mp permit u h) :
        us.all (permitted t selected) = true)

/-- Erasing the member lists of foreign nominals preserves the old, concrete
row judgment in BOTH directions (including previously ill-formed field paths). -/
theorem row_projection (s : Scope) (selected : Nat) (op : Op) : admitRow s selected op = admitRow (project s) selected op :=
  Bool.eq_iff_iff.mpr ⟨admit_transfer (agrees_projection s),
    admit_transfer (agrees_projection s).symm⟩

theorem body_projection (s : Scope) (bodies : List CheckedBody) :
    admitUnit ⟨s,bodies⟩ = admitUnit ⟨project s,bodies⟩ := by
  simp only [admitUnit]
  congr 1
  funext body
  congr 1
  funext row
  exact row_projection s body.definition row.op

/-- The semantic receipt carries a fixed locally numbered body and all of its
other checking inputs. 'facts' is the remaining normalized input (including
typing, ownership, destruction and selected callable contracts). Its producer
must supply the actual input used by the skipped judgment. -/
structure Input (α : Type) where
  scope : Scope
  bodies : List CheckedBody
  facts : α

def publicInput (i : Input α) : Input α := {i with scope := project i.scope}

def admission (ordinary : Input α → Bool) (i : Input α) : Bool :=
  ordinary (publicInput i) && admitUnit ⟨i.scope,i.bodies⟩

/-- An unchanged public input preserves both outcomes, for any ordinary checker
that operates on that public input. The seal check in the conclusion still runs
over the concrete old and new graphs, not over a pre-erased type table. -/
theorem admission_invariant (ordinary : Input α → Bool) {before after : Input α}
    (same : publicInput before = publicInput after) :
    admission ordinary before = admission ordinary after := by
  have old := body_projection before.scope before.bodies
  have new := body_projection after.scope after.bodies
  have sameAccess :=  old.trans ((congrArg
    (fun i : Input α => admitUnit ⟨i.scope,i.bodies⟩) same).trans new.symm)
  unfold admission
  rw [same,sameAccess]

/-- A reused admission entails absence of each representation access in the new
concrete body, even when a formerly nonexistent field is now in range. -/
theorem reused_forbids_access (ordinary : Input α → Bool) {before after : Input α}
    (same : publicInput before = publicInput after) (previous : admission ordinary before = true)
    (bodyIn : f ∈ after.bodies) (rowIn : row ∈ f.rows)
    (sealedAt : after.scope.owner use.ty = some decl)
    (foreign : after.scope.principal ≠ decl.principal) : ¬ Accesses after.scope row.op use := by
  have checked := (Bool.and_eq_true_iff.mp ((admission_invariant ordinary same) ▸ previous)).2
  let u : UnitView := ⟨after.scope,after.bodies⟩
  have link : Linked [u] := .add .empty checked
  exact linked_forbids_foreign link (List.mem_singleton_self u) bodyIn rowIn sealedAt foreign

/-- Each revision keeps its own freshly rebound, concretely numbered unit. The
ordinary checker consumes the canonical program and its complete checking facts.
A newly inserted private type may shift types used by the client in 'unit'. -/
structure Rebound (α : Type) where
  unit : UnitView
  canonical : α

def reboundAdmission (ordinary : α → Bool) (i : Rebound α) : Bool :=
  admitUnit i.unit && ordinary i.canonical

/-- Replay on the actual boundary. Both concrete seal passes run independently,
including all dynamic signatures, paths and structural rows. Only ordinary
admission is transferred. Physical tables can have different lengths and the
typed roots in the two bodies can have different ordinals. -/
theorem rebound_invariant (ordinary : α → Bool) {before after : Rebound α}
    (oldBound : admitUnit before.unit = true) (newBound : admitUnit after.unit = true)
    (same : before.canonical = after.canonical) :
    reboundAdmission ordinary before = reboundAdmission ordinary after := by
  simp only [reboundAdmission, oldBound, newBound, Bool.true_and, same]

theorem rebound_forbids_access (ordinary : α → Bool) {before after : Rebound α}
    (previous : reboundAdmission ordinary before = true) (same : before.canonical = after.canonical)
    (newBound : admitUnit after.unit = true)
    (bodyIn : f ∈ after.unit.definitions) (rowIn : r ∈ f.rows)
    (sealedAt : after.unit.scope.owner use.ty = some decl)
    (foreign : after.unit.scope.principal ≠ decl.principal) :
    reboundAdmission ordinary after = true ∧ ¬ Accesses after.unit.scope r.op use := by
  have oldBound := (Bool.and_eq_true_iff.mp previous).1
  have admitted := (rebound_invariant ordinary oldBound newBound same) ▸ previous
  exact ⟨admitted, linked_forbids_foreign (.add .empty newBound)
    (List.mem_singleton_self after.unit) bodyIn rowIn sealedAt foreign⟩

#print axioms rebound_invariant
#print axioms rebound_forbids_access
#print axioms row_projection
#print axioms admission_invariant
#print axioms reused_forbids_access

end OpaqueAdmission
