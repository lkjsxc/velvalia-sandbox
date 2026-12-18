import Init

/-! Bounded package judgment. The decoder checks a restricted type-map summary; scalar
and general ownership checking remain production obligations. The parameter is
opaque: this model permits transfer and cleanup, never representation inspection. -/
namespace PackageRule

/-- Declared fixture label. Authentication of the selected production package
and its original owner is a separate boundary obligation. -/
structure Brand where
  principal : String
  family : String
  deriving DecidableEq, Repr

/-- Supplied model facts; decoded controls bind their Copy/Drop summaries to the
restricted fixture graph. Production fact derivation remains outside this type. -/
structure Actual where
  copy : Bool
  drop : Option String
  views : Bool := false
  mustConsume : Bool := false
  effects : List String := []
  deriving DecidableEq, Repr

def Actual.owned (a : Actual) : Bool :=
  !a.views && !a.mustConsume && (!a.copy || a.drop.isNone)

theorem copy_has_no_drop {a : Actual} (ok : a.owned = true) (copy : a.copy = true) :
    a.drop = none := by
  cases h : a.drop <;> simp_all [Actual.owned]

theorem destructor_is_affine {a : Actual} (ok : a.owned = true) (drop : a.drop = some target) :
    a.copy = false := by
  cases h : a.copy <;> simp_all [Actual.owned]

inductive Mode
  | move | copy
  deriving DecidableEq, Repr

inductive Role
  | parameter | family (brand : Brand) | scalar
  deriving DecidableEq, Repr

/-- Scalar rows retain all instruction tokens. A represented field projection
is exactly field 0; the decoder refuses deeper access and parameter inspection. -/
inductive Op
  | scalar (tokens : List String)
  | make (brand : Brand) (dst src : Nat)
  | take (brand : Brand) (mode : Mode) (dst src : Nat)
  | inspect (brand : Brand) (tokens : List String)
  | transfer (role : Role) (mode : Mode) (dst src : Nat)
  | drop (role : Role) (conditional : Bool) (src : Nat)
  | ret (role : Role) (src : Nat)
  deriving DecidableEq, Repr

structure Row where
  site : String
  op : Op
  deriving DecidableEq, Repr

structure Body where
  result : Nat
  parameters : Nat
  locals : List Nat
  metadata : List String
  rows : List Row
  deriving DecidableEq, Repr

structure Template where
  brand : Brand
  operation : String
  parameter : Nat
  representation : Nat
  body : Body
  deriving DecidableEq, Repr

/-- The model records a declared brand to label decoded accesses. Production
PackageInstance has no owner field: authenticated provider lookup supplies it. -/
structure Instance where
  brand : Brand
  operation : String
  argument : Nat
  representation : Nat
  types : List Nat
  body : Body
  deriving DecidableEq, Repr

def Op.access : Op → Option Brand
  | .make b _ _ | .take b _ _ _ | .inspect b _ => some b
  | _ => none

/-- Abstract T remains affine for Copy actuals. Specialization retains exact
move and cleanup rows; it never re-elaborates an ordinary Copy specialization. -/
def Op.abstractOK (brand : Brand) : Op → Bool
  | .make b _ _ | .take b .move _ _ => b == brand
  | .take _ .copy _ _ | .inspect _ _ => false
  | .transfer .parameter .copy _ _ | .transfer (.family _) .copy _ _ => false
  | .transfer (.family b) .move _ _ | .drop (.family b) _ _
  | .ret (.family b) _ => b == brand
  | _ => true

def abstractRows (t : Template) : Bool := t.body.rows.all (fun r => r.op.abstractOK t.brand)

theorem abstract_access_owned (ok : abstractRows t = true)
    (member : row ∈ t.body.rows) (access : row.op.access = some b) : b = t.brand := by
  have one := List.all_eq_true.mp ok row member
  cases h : row.op <;> simp_all [Op.access, Op.abstractOK]
  next brand mode dst src => cases mode <;> simp_all [Op.abstractOK]

def mappedBody (t : Template) (i : Instance) : Option Body := do
  let result ← i.types[t.body.result]?
  let locals ← t.body.locals.mapM (fun ty => i.types[ty]?)
  return {t.body with result, locals}

/-- The decoded schema validates the complete type map. This relation binds all
signature, local, contract and instruction rows, on fresh and reused admission. -/
def corresponds (t : Template) (a : Actual) (i : Instance) : Bool :=
  a.owned && i.brand == t.brand && i.operation == t.operation &&
  i.argument != i.representation &&
  i.types[t.parameter]? == some i.argument &&
  i.types[t.representation]? == some i.representation &&
  mappedBody t i == some i.body

theorem correspondence_brand (ok : corresponds t a i = true) : i.brand = t.brand := by
  simp only [corresponds, Bool.and_eq_true] at ok
  simpa using ok.1.1.1.1.1.2

theorem correspondence_rows (ok : corresponds t a i = true) :
    i.body.rows = t.body.rows := by
  have matched : mappedBody t i = some i.body := by
    simpa using (Bool.and_eq_true_iff.mp ok).2
  unfold mappedBody at matched
  cases result : i.types[t.body.result]? with
  | none => simp [result] at matched
  | some r =>
    cases locals : t.body.locals.mapM (fun ty => i.types[ty]?) with
    | none => simp [result,locals] at matched
    | some ls =>
      have equal : {t.body with result := r, locals := ls} = i.body := by
        simpa [result,locals] using matched
      exact (congrArg Body.rows equal).symm

theorem correspondence_access (templateOK : abstractRows t = true)
    (instanceOK : corresponds t a i = true) (member : r ∈ i.body.rows)
    (access : r.op.access = some b) : b = t.brand := by
  rw [correspondence_rows instanceOK] at member
  exact abstract_access_owned templateOK member access

theorem instruction_mutation_refused (different : i.body.rows ≠ t.body.rows) :
    corresponds t a i = false := by
  cases h : corresponds t a i with
  | false => rfl
  | true => exact False.elim (different (correspondence_rows h))

/-- A certificate designates only its operation frame, never surrounding code.
Its selected template brand is declared here, not cryptographically authenticated. -/
structure Certificate where
  template : Template
  actual : Actual
  candidate : Instance
  abstractOK : abstractRows template = true
  correspondence : corresponds template actual candidate = true

theorem certified_access (c : Certificate) (member : r ∈ c.candidate.body.rows)
    (access : r.op.access = some b) : b = c.template.brand :=
  correspondence_access c.abstractOK c.correspondence member access

/-- Allowed brands are explicit full (principal, family) labels. Possessing a
certificate does not add its brand to any ordinary client's allowed list. -/
def clientRowOK (permitted : List Brand) (r : Row) : Bool :=
  match r.op.access with | none => true | some b => decide (b ∈ permitted)

def clientBodyOK (permitted : List Brand) (rows : List Row) : Bool :=
  rows.all (clientRowOK permitted)

theorem client_access_permitted (admit : clientBodyOK permitted rows = true)
    (member : row ∈ rows) (access : row.op.access = some b) : b ∈ permitted := by
  have one := List.all_eq_true.mp admit row member
  simpa [clientRowOK,access] using one

theorem client_no_privilege (admit : clientBodyOK permitted rows = true)
    (member : row ∈ rows) (access : row.op.access = some b)
    (foreign : b ∉ permitted) : False :=
  foreign (client_access_permitted admit member access)

theorem distinct_families (left right : Certificate)
    (different : left.template.brand.family ≠ right.template.brand.family) :
    left.candidate.brand ≠ right.candidate.brand := by
  intro equal
  have families := congrArg Brand.family equal
  rw [correspondence_brand left.correspondence, correspondence_brand right.correspondence] at families
  exact different families

/-- One opaque payload token. Moving, wrapping and unwrapping change its location
and form. Completed destruction or return accounts for that same token. -/
inductive Form
  | payload | wrapped
  deriving DecidableEq, Repr

structure State where
  carrier : Option Nat
  form : Form
  shells : List Nat := []
  returned : Bool := false
  destroyed : Nat := 0
  deriving DecidableEq, Repr

def mass (s : State) : Nat :=
  (if s.carrier.isSome then 1 else 0) + (if s.returned then 1 else 0) + s.destroyed

inductive Action
  | nop | move (src dst : Nat) | wrap (src dst : Nat) | unwrap (src dst : Nat)
  | dispose (src : Nat) (conditional : Bool) | ret (src : Nat) (form : Form)
  deriving DecidableEq, Repr

private def vacant (s : State) (dst : Nat) : Bool := !(s.shells.contains dst)
private def remove (xs : List Nat) (x : Nat) : List Nat := xs.filter (· != x)

def step (s : State) : Action → Option State
  | .nop => some s
  | .move x d =>
    if s.carrier = some x ∧ vacant s d then some {s with carrier := some d} else none
  | .wrap x d =>
    if s.carrier = some x ∧ s.form = .payload ∧ vacant s d then
      some {s with carrier := some d, form := .wrapped} else none
  | .unwrap x d =>
    if s.carrier = some x ∧ s.form = .wrapped ∧ x != d ∧ vacant s d then
      some {s with carrier := some d, form := .payload, shells := x :: s.shells} else none
  | .dispose x cond =>
    if s.carrier = some x then
      some {s with carrier := none, destroyed := s.destroyed + 1}
    else if x ∈ s.shells ∨ cond = true then some {s with shells := remove s.shells x}
    else none
  | .ret x form =>
    if s.carrier = some x ∧ s.form = form ∧ s.shells.isEmpty ∧ !s.returned then
      some {s with carrier := none, returned := true} else none

theorem step_mass (executed : step s op = some next) : mass next = mass s := by
  cases op with
  | nop => cases executed; rfl
  | move src dst | wrap src dst | unwrap src dst =>
    simp only [step] at executed
    split at executed
    next guard => cases executed; simp [mass,guard.1]
    next => contradiction
  | dispose src cond =>
    simp only [step] at executed
    split at executed
    next guard =>
      cases executed
      simp [mass,guard,Nat.add_assoc,Nat.add_comm,Nat.add_left_comm]
    next noCarrier =>
      split at executed
      · cases executed; rfl
      · contradiction
  | ret src form =>
    simp only [step] at executed
    split at executed
    next guard =>
      cases executed
      have clear : s.returned = false := by simpa using guard.2.2.2
      simp [mass,guard.1,clear]
    next => contradiction

def run (s : State) : List Action → Option State
  | [] => some s
  | op :: rest => do run (← step s op) rest

theorem run_mass (executed : run s ops = some next) : mass next = mass s := by
  induction ops generalizing s with
  | nil => cases executed; rfl
  | cons op rest ih =>
    cases one : step s op with
    | none => simp [run,one] at executed
    | some mid =>
      have suffix : run mid rest = some next := by simpa [run,one] using executed
      exact (ih suffix).trans (step_mass one)

def entry (form : Form) : State := ⟨some 0,form,[],false,0⟩

theorem one_payload_account (executed : run (entry form) ops = some result) :
    mass result = 1 := by simpa [entry,mass] using run_mass executed

theorem normal_return_preserves_payload
    (executed : run (entry form) ops = some result)
    (normal : result.returned = true) :
    result.carrier = none ∧ result.destroyed = 0 := by
  have one := one_payload_account executed
  cases carrier : result.carrier <;>
    simp only [mass,carrier,normal,Option.isSome,Bool.false_eq_true,if_false,if_true,Nat.zero_add] at one
  · exact ⟨rfl,Nat.add_left_cancel (show 1 + result.destroyed = 1 + 0 from one)⟩
  · have bad : 2 ≤ 1 := by simpa only [one] using (Nat.le_add_right 2 result.destroyed)
    exact False.elim ((Nat.not_succ_le_self 1) bad)

theorem cleanup_at_most_once (executed : run (entry form) ops = some result) :
    result.destroyed ≤ 1 := by
  have one := one_payload_account executed
  exact one ▸ Nat.le_add_left _ _

theorem double_wrap_refused (different : src ≠ dst) :
    run ⟨some src,.payload,[],false,0⟩ [.wrap src dst,.wrap src other] = none := by
  simp [run,step,vacant,different,Ne.symm different]

/-- Project exactly decoded owned-value rows to the token machine. -/
def Op.action : Op → Option Action
  | .scalar _ | .transfer .scalar _ _ _ | .drop .scalar _ _ => some .nop
  | .make _ dst src => some (.wrap src dst)
  | .take _ .move dst src => some (.unwrap src dst)
  | .transfer _ .move dst src => some (.move src dst)
  | .drop _ cond src => some (.dispose src cond)
  | .ret .parameter src => some (.ret src .payload)
  | .ret (.family _) src => some (.ret src .wrapped)
  | _ => none

def actions (rows : List Row) : Option (List Action) := rows.mapM (fun r => r.op.action)

theorem specialization_flow (c : Certificate) :
    actions c.candidate.body.rows = actions c.template.body.rows := by
  rw [correspondence_rows c.correspondence]

/-- The complete bounded judgment combines the admitted abstract resource path
with exact specialization. One abstract admission can serve many actuals. -/
structure Admission where
  certificate : Certificate
  form : Form
  code : List Action
  result : State
  signature : certificate.template.body.parameters = 1 ∧
    (if form = .payload then
      certificate.template.body.locals[0]? = some certificate.template.parameter ∧
      certificate.template.body.result = certificate.template.representation
    else
      certificate.template.body.locals[0]? = some certificate.template.representation ∧
      certificate.template.body.result = certificate.template.parameter)
  decoded : actions certificate.template.body.rows = some code
  executed : run (entry form) code = some result
  normal : result.returned = true

theorem admitted_package_sound (a : Admission) :
    (∀ r ∈ a.certificate.candidate.body.rows, ∀ b,
      r.op.access = some b → b = a.certificate.template.brand) ∧
    actions a.certificate.candidate.body.rows = some a.code ∧
    a.result.carrier = none ∧ a.result.destroyed = 0 := by
  refine ⟨fun r hr b hb => certified_access a.certificate hr hb, ?_, ?_⟩
  · rw [specialization_flow a.certificate]
    exact a.decoded
  · exact normal_return_preserves_payload a.executed a.normal

theorem correspondence_owned (ok : corresponds t a i = true) : a.owned = true := by
  simp only [corresponds, Bool.and_eq_true] at ok
  exact ok.1.1.1.1.1.1

theorem admitted_copy_drop (a : Admission) :
    a.certificate.actual.owned = true ∧
    (a.certificate.actual.copy = true → a.certificate.actual.drop = none) := by
  have owned := correspondence_owned a.certificate.correspondence
  exact ⟨owned,fun copy => copy_has_no_drop owned copy⟩

/-- Select the destructor summary carried by Actual. Decoded controls obtain it
from their fixture graph; authenticated production facts remain a separate
obligation. A moved shell has no payload cleanup in this model. -/
def cleanupTarget (a : Actual) (ownsPayload : Bool) : Option String :=
  if ownsPayload then a.drop else none

theorem cleanup_target_bound : cleanupTarget a true = a.drop := rfl
theorem shell_has_no_payload_cleanup : cleanupTarget a false = none := rfl

theorem copy_has_no_payload_cleanup (owned : a.owned = true) (copy : a.copy = true)
    (live : Bool) : cleanupTarget a live = none := by
  simp [cleanupTarget,copy_has_no_drop owned copy]

/-- Conservative public cleanup(T) bound for this decoded slice. Whole-family
cleanup may visit T; scalar cleanup does not add a parameter obligation. -/
def Op.parameterCleanup : Op → Bool
  | .drop .parameter _ _ | .drop (.family _) _ _ => true
  | _ => false

def Template.cleanupBound (t : Template) : Bool :=
  t.body.rows.any (fun row => row.op.parameterCleanup)

/-- A current certificate is mandatory before row-erasing semantic exposure.
This retains the syntactic cleanup bound; concrete effect checking and native
emission of the complete current body remain production obligations. -/
structure Exposure where
  brand : Brand
  operation : String
  argument : Nat
  representation : Nat
  result : Nat
  parameters : Nat
  actual : Actual
  cleanupBound : Bool
  deriving DecidableEq, Repr

def expose (c : Certificate) : Exposure :=
  ⟨c.candidate.brand,c.candidate.operation,c.candidate.argument,c.candidate.representation,
   c.candidate.body.result,c.candidate.body.parameters,c.actual,c.template.cleanupBound⟩

theorem exposure_cleanup_bound (old current : Certificate) (same : expose old = expose current) :
    old.template.cleanupBound = current.template.cleanupBound :=
  congrArg Exposure.cleanupBound same

theorem changed_cleanup_changes_exposure (old current : Certificate)
    (different : old.template.cleanupBound ≠ current.template.cleanupBound) :
    expose old ≠ expose current :=
  fun same => different (exposure_cleanup_bound old current same)

/-- Equality bookkeeping for this explicit exposure projection. It does not
prove production cache adequacy, authentication, effects, or backend refinement. -/
theorem exposure_judgment_transport (old current : Certificate) (same : expose old = expose current)
    (consumerJudgment : Exposure → Prop) :
    consumerJudgment (expose old) ↔ consumerJudgment (expose current) := by rw [same]

#print axioms admitted_package_sound
#print axioms admitted_copy_drop
#print axioms correspondence_rows
#print axioms instruction_mutation_refused
#print axioms certified_access
#print axioms client_access_permitted
#print axioms client_no_privilege
#print axioms distinct_families
#print axioms step_mass
#print axioms normal_return_preserves_payload
#print axioms cleanup_at_most_once
#print axioms double_wrap_refused
#print axioms specialization_flow
#print axioms copy_has_no_payload_cleanup
#print axioms cleanup_target_bound
#print axioms exposure_cleanup_bound
#print axioms changed_cleanup_changes_exposure
#print axioms exposure_judgment_transport
end PackageRule
