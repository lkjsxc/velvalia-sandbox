import Obligation

/-! Kernel ownership facts relevant to the marked *root* and its exact field 0.
The concrete slot `full` means the obligation is outstanding. Moving a strict
descendant of field 0 does not discharge it. Ordinary pre-existing access,
initialization and loan checks may impose further restrictions on each row.
-/

namespace Obligation

inductive Slot where
  | absent | full | shell
  deriving DecidableEq, Repr

def slot (s : State) (i : Nat) : Slot :=
  if i ∈ s.whole then .full else if i ∈ s.shell then .shell else .absent

structure Facts where
  live : Bool
  maybeLive : Bool
  moved : Bool
  definitelyMoved : Bool
  deriving DecidableEq, Repr

/-- Both move bits refer to the exact place `local.field(0)`. -/
def Facts.represents (f : Facts) : Slot → Prop
  | .absent => f.live = false ∧ f.definitelyMoved = false
  | .full => f.maybeLive = true ∧ f.definitelyMoved = false
  | .shell => f.maybeLive = true ∧ f.moved = true

def Facts.exact : Slot → Facts
  | .absent => ⟨false, false, false, false⟩
  | .full => ⟨true, true, false, false⟩
  | .shell => ⟨true, true, true, true⟩

theorem exact_represents (x : Slot) : (Facts.exact x).represents x := by
  cases x <;> simp [Facts.exact, Facts.represents]

/-- Kernel `merge` for two reachable arms: intersection of definite facts,
union of possible facts. Unreachable arms are discarded by the kernel. -/
def Facts.join (a b : Facts) : Facts :=
  ⟨a.live && b.live, a.maybeLive || b.maybeLive,
   a.moved || b.moved, a.definitelyMoved && b.definitelyMoved⟩

theorem join_represents_left {a : Facts} (b : Facts) {x : Slot}
    (h : a.represents x) : (a.join b).represents x := by
  cases x <;> simp_all [Facts.represents, Facts.join]

theorem join_represents_right (a : Facts) {b : Facts} {x : Slot}
    (h : b.represents x) : (a.join b).represents x := by
  cases x <;> simp_all [Facts.represents, Facts.join]

/-- The relevant guards of the reachable Drop/DropIf rule, after projecting
ordinary access checks. An absent conditional root is a no-op. An ordinary
drop needs definite root liveness. Both require field 0 definitely moved
whenever cleanup may destroy a live root. Conditional field cleanup may skip
only the exact previously moved field. -/
def rootDropOK (f : Facts) (cond : Bool) : Bool :=
  (cond && !f.maybeLive) || ((f.live || (cond && f.maybeLive)) && f.definitelyMoved)

def fieldDropOK (f : Facts) (cond : Bool) : Bool := cond && f.live && f.definitelyMoved

theorem full_cannot_drop {f : Facts} (h : f.represents .full) (cond : Bool) :
    rootDropOK f cond = false ∧ fieldDropOK f cond = false := by
  simp_all [Facts.represents, rootDropOK, fieldDropOK]

theorem root_drop_steps {f : Facts} {s : State} {i : Nat} {cond : Bool}
    (h : f.represents (slot s i)) (ok : rootDropOK f cond = true) :
    (step s (if cond then .dropIf i else .drop i)).isSome = true := by
  by_cases whole : i ∈ s.whole
  · simp [slot, whole] at h
    simp [((full_cannot_drop h cond).1)] at ok
  · by_cases shell : i ∈ s.shell
    · cases cond <;> simp [step, whole, shell]
    · simp [slot, whole, shell, Facts.represents] at h
      cases cond <;> simp_all [rootDropOK, step]

theorem field_drop_steps {f : Facts} {s : State} {i : Nat} {cond : Bool}
    (h : f.represents (slot s i)) (ok : fieldDropOK f cond = true) :
    (step s (.dropField i cond)).isSome = true := by
  by_cases whole : i ∈ s.whole
  · simp [slot, whole] at h
    simp [((full_cannot_drop h cond).2)] at ok
  · by_cases shell : i ∈ s.shell
    · simp_all [step, fieldDropOK]
    · simp_all [slot, Facts.represents, fieldDropOK]

/-- Whole reads, moves, direct-call arguments and the returned operand need
the initialized root and no overlapping moved descendant. Looking only at
the exact field is a necessary condition of that stronger access check. -/
theorem whole_access {f : Facts} {s : State} {i : Nat} (h : f.represents (slot s i))
    (live : f.live = true) (noMove : f.moved = false) : i ∈ s.whole := by
  by_cases whole : i ∈ s.whole
  · exact whole
  · by_cases shell : i ∈ s.shell <;> simp_all [slot, Facts.represents]

/-- `put` and whole assignment to an owned root need absence. `Return`
consumes its operand and then requires this same absence in every residual
slot. Thus even a raw body omitting all cleanup cannot lose a live token. -/
theorem no_maybe_means_absent {f : Facts} {s : State} {i : Nat}
    (h : f.represents (slot s i)) (clear : f.maybeLive = false) :
    i ∉ s.whole ∧ i ∉ s.shell := by
  by_cases whole : i ∈ s.whole <;> by_cases shell : i ∈ s.shell <;>
    simp_all [slot, Facts.represents]

/-- The shape pass rejects exclusive access to any projection of a marked
owner through Borrow, SliceBorrow or ViewRange. Assign applies the same
root/path test on reachable writes. Whole assignments still require an empty
destination. In particular no marked-token temporary is needed to detect the
loan that would otherwise let a helper replace an ordinary payload field. -/
inductive PlaceAccess where
  | assign | borrow (mutable : Bool) | sliceBorrow (mutable : Bool) | viewRange (mutable : Bool)

def guardedAccess (a : PlaceAccess) : Bool :=
  match a with
  | .assign => true
  | .borrow m | .sliceBorrow m | .viewRange m => m

def placeOK (markedRoot projected : Bool) (a : PlaceAccess) : Bool :=
  !(markedRoot && projected && guardedAccess a)

theorem marked_projection_readonly {a : PlaceAccess} (admit : placeOK true true a = true) :
    a = .borrow false ∨ a = .sliceBorrow false ∨ a = .viewRange false := by
  cases a <;> simp_all [placeOK, guardedAccess]

/-- The unsupported correlation is demonstrable: a path on which the shell
exists and another on which the owner moved whole cannot share one cleanup. -/
example : rootDropOK ((Facts.exact .shell).join (Facts.exact .absent)) true = false := rfl

/-- The type checker first collects the direct children, then extends the
list with non-inline indirections and function/dyn signature positions.
Numerical type indices can form cycles; the proof needs no acyclicity. -/
structure Signature where
  params : List Nat
  result : Nat
  deriving Repr

inductive TypeRow where
  | leaf
  | record (marked copy : Bool) (fields : List Nat)
  | sum (variants : List (List Nat))
  | one (child : Nat) -- Array, Ref, Slice, Vec, Box or Guard
  | cell (child : Nat) -- Cell or RefCell
  | callable (sig : Signature)
  | dynSlots (sigs : List Signature)
  deriving Repr

def TypeRow.children : TypeRow → List Nat
  | .leaf => []
  | .record _ _ fields => fields
  | .sum variants => variants.flatten
  | .one child | .cell child => [child]
  | .callable sig => sig.params ++ [sig.result]
  | .dynSlots sigs => sigs.flatMap (fun sig => sig.params ++ [sig.result])

def TypeRow.marked : TypeRow → Bool
  | .record m _ _ => m
  | _ => false

/-- Cell and RefCell allow writes through shared access. A dyn interface
can hide that storage in the concrete implementation, even when its slot
signature contains only scalars. -/
def TypeRow.excludedInPayload : TypeRow → Bool
  | .cell _ | .dynSlots _ => true
  | _ => false

/-- Depth-first worklist. Each expanded row is marked before its children
are enqueued. The root contributes one pending item and each expanded row
contributes at most its declared edge count, including duplicate edges.
The structural recursion budget therefore covers cyclic graphs too. -/
private def visit (rows : List TypeRow) : Nat → List Nat → List Nat → Option (List Nat)
  | _, [], seen => some seen
  | 0, _ :: _, _ => none
  | n+1, i :: todo, seen =>
    if i ∈ seen then visit rows n todo seen
    else match rows[i]? with
    | none => none
    | some row =>
      if row.excludedInPayload then none else visit rows n (row.children ++ todo) (i :: seen)

def payloadTypesOK (rows : List TypeRow) (start : Nat) : Bool :=
  (visit rows (1 + (rows.map (·.children.length)).sum) [start] []).isSome

/-- Every checked node has an allowed layout, and every declared child is
checked. Budget exhaustion cannot justify admission. -/
private def checkedAt (rows : List TypeRow) (out : List Nat) (i : Nat) : Prop :=
  ∃ row, rows[i]? = some row ∧ row.excludedInPayload = false ∧ ∀ c ∈ row.children, c ∈ out

private theorem visit_spec {rows : List TypeRow} {fuel : Nat} {todo seen out : List Nat}
    (ok : visit rows fuel todo seen = some out) :
    (∀ i ∈ seen ++ todo, i ∈ out) ∧ (∀ i ∈ out, i ∉ seen → checkedAt rows out i) := by
  induction fuel generalizing todo seen with
  | zero => cases todo <;> simp_all [visit]
  | succ n ih =>
    cases todo with
    | nil => simp_all [visit]
    | cons i todo =>
      by_cases old : i ∈ seen
      · have sub := ih (by simpa [visit, old] using ok : visit rows n todo seen = some out)
        constructor
        · intro x hx
          apply sub.1
          simp only [List.mem_append, List.mem_cons] at hx ⊢
          rcases hx with h | rfl | h
          · exact Or.inl h
          · exact Or.inl old
          · exact Or.inr h
        · exact sub.2
      · cases found : rows[i]? with
        | none => simp [visit, old, found] at ok
        | some row =>
          by_cases bad : row.excludedInPayload = true
          · simp [visit, old, found, bad] at ok
          · have sub := ih (by simpa [visit, old, found, bad] using ok :
                visit rows n (row.children ++ todo) (i :: seen) = some out)
            constructor
            · intro x hx
              apply sub.1
              simp only [List.mem_append, List.mem_cons] at hx ⊢
              rcases hx with h | rfl | h
              · exact Or.inl (Or.inr h)
              · exact Or.inl (Or.inl rfl)
              · exact Or.inr (Or.inr h)
            · intro x hx fresh
              by_cases eqn : x = i
              · subst x
                refine ⟨row,found,by simpa using bad,?_⟩
                intro c hc
                exact sub.1 c (by simp [hc])
              · exact sub.2 x hx (by simp [eqn, fresh])

/-- Finite walks in the declared graph. The index may repeat; a cycle can
be traversed any number of times before leaving it. -/
inductive TypeReach (rows : List TypeRow) (start : Nat) : Nat → Prop where
  | root : TypeReach rows start start
  | edge (path : TypeReach rows start i) (found : rows[i]? = some row)
      (child : c ∈ row.children) : TypeReach rows start c

theorem payloadTypesOK_sound {rows : List TypeRow} {start i : Nat} {row : TypeRow}
    (admit : payloadTypesOK rows start = true) (path : TypeReach rows start i)
    (found : rows[i]? = some row) : row.excludedInPayload = false := by
  unfold payloadTypesOK at admit
  cases done : visit rows (1 + (rows.map (·.children.length)).sum) [start] [] with
  | none => simp [done] at admit
  | some out =>
    have spec := visit_spec done
    have closed : ∀ k ∈ out, checkedAt rows out k := fun k hk => spec.2 k hk (by simp)
    have reached : i ∈ out := by
      clear found
      induction path with
      | root => exact spec.1 start (by simp)
      | edge _ atRow child ih =>
        obtain ⟨_, checked, _, children⟩ := closed _ ih
        cases atRow.symm.trans checked
        exact children _ child
    obtain ⟨_, checked, good, _⟩ := closed _ reached
    cases found.symm.trans checked
    exact good

private def plain (rows : List TypeRow) (i : Nat) : Bool :=
  (rows[i]?).any (fun row => !row.marked)

/-- The existing recursive kernel `is_copy` predicate is an input. The
obligation delta only queries it on the exact sole payload. -/
def rowOK (rows : List TypeRow) (isCopy : Nat → Bool) (row : TypeRow) : Bool :=
  row.children.all (plain rows) &&
    match row with
    | .record true false [inner] => !isCopy inner && payloadTypesOK rows inner
    | .record true _ _ => false
    | _ => true

def schemaOK (rows : List TypeRow) (isCopy : Nat → Bool) (dynWitnesses : List Nat) : Bool :=
  rows.all (rowOK rows isCopy) && dynWitnesses.all (plain rows)

private theorem plain_unmarked {rows : List TypeRow} {i : Nat} {row : TypeRow}
    (found : rows[i]? = some row) (h : plain rows i = true) : row.marked = false := by
  simpa [plain, found] using h

theorem checked_edge_unmarked {rows : List TypeRow} {isCopy : Nat → Bool}
    {w : List Nat} {parent child : TypeRow} {i : Nat} (ok : schemaOK rows isCopy w = true)
    (atParent : parent ∈ rows) (edge : i ∈ parent.children) (found : rows[i]? = some child) :
    child.marked = false := by
  have checked := (List.all_eq_true.mp (Bool.and_eq_true_iff.mp ok).1) parent atParent
  exact plain_unmarked found (List.all_eq_true.mp (Bool.and_eq_true_iff.mp checked).1 i edge)

theorem checked_witness_unmarked {rows : List TypeRow} {isCopy : Nat → Bool}
    {w : List Nat} {i : Nat} {row : TypeRow} (ok : schemaOK rows isCopy w = true)
    (witness : i ∈ w) (found : rows[i]? = some row) : row.marked = false :=
  plain_unmarked found (List.all_eq_true.mp (Bool.and_eq_true_iff.mp ok).2 i witness)

theorem checked_marked_shape {rows : List TypeRow} {isCopy : Nat → Bool}
    {copy : Bool} {fields : List Nat} (ok : rowOK rows isCopy (.record true copy fields) = true) :
    ∃ i, copy = false ∧ fields = [i] ∧ isCopy i = false := by
  cases copy <;> cases fields with
  | nil => simp [rowOK] at ok
  | cons i tail =>
    cases tail <;> simp_all [rowOK]

theorem checked_payload_types {rows : List TypeRow} {isCopy : Nat → Bool}
    {w : List Nat} {payload i : Nat} {row : TypeRow} (ok : schemaOK rows isCopy w = true)
    (owner : TypeRow.record true false [payload] ∈ rows)
    (path : TypeReach rows payload i) (found : rows[i]? = some row) : row.excludedInPayload = false := by
  have checked := List.all_eq_true.mp (Bool.and_eq_true_iff.mp ok).1 _ owner
  exact payloadTypesOK_sound (Bool.and_eq_true_iff.mp (Bool.and_eq_true_iff.mp checked).2).2 path found

theorem checked_payload_no_dyn {rows : List TypeRow} {isCopy : Nat → Bool}
    {w : List Nat} {payload i : Nat} {sigs : List Signature} (ok : schemaOK rows isCopy w = true)
    (owner : TypeRow.record true false [payload] ∈ rows)
    (path : TypeReach rows payload i) (found : rows[i]? = some (.dynSlots sigs)) : False := by
  have impossible := checked_payload_types ok owner path found
  cases impossible

-- A self-cycle terminates. A later outgoing edge from a cycle must still be checked.
example : payloadTypesOK [.one 0] 0 = true := rfl
example : payloadTypesOK [.record false false [1,2], .one 0, .cell 0] 0 = false := rfl
example : payloadTypesOK [.one 1, .cell 2, .leaf] 0 = false := rfl
example : payloadTypesOK [.one 1, .dynSlots [⟨[], 2⟩], .leaf] 0 = false := rfl
example : payloadTypesOK [.record false false [1,2], .one 0, .dynSlots []] 0 = false := rfl

/-- The intrinsic's argument and result types are mandatory, including on
unreachable rows which the kernel still type-checks. -/
def intrinsicOK (rows : List TypeRow) (dst : Nat) (args : List Nat) : Bool :=
  (dst :: args).all (plain rows)

theorem checked_intrinsic_unmarked {rows : List TypeRow} {dst i : Nat}
    {args : List Nat} {row : TypeRow} (ok : intrinsicOK rows dst args = true)
    (used : i ∈ dst :: args) (found : rows[i]? = some row) : row.marked = false :=
  plain_unmarked found (List.all_eq_true.mp ok i used)

#print axioms payloadTypesOK_sound
#print axioms checked_payload_types
#print axioms checked_payload_no_dyn
#print axioms marked_projection_readonly
#print axioms checked_edge_unmarked
#print axioms checked_witness_unmarked
#print axioms checked_marked_shape
#print axioms checked_intrinsic_unmarked
#print axioms join_represents_left
#print axioms join_represents_right
#print axioms root_drop_steps
#print axioms field_drop_steps
#print axioms whole_access
#print axioms no_maybe_means_absent

end Obligation
