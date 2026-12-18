import SealedOwners

namespace Vva.Sealed.Even

/-- The stable type/export keys are independent of physical layout. -/
structure Definition where
  owner : Principal
  typeKey : Nat
  makeKey : Nat
  readKey : Nat
  lawKey : Nat
  fields : List String

def Definition.publicView (d : Definition) : Surface :=
  ⟨d.owner, d.typeKey, d.makeKey, d.readKey, d.readKey, 1, d.lawKey, 1⟩

def before : Definition := ⟨⟨1,3⟩, 7, 10, 11, 4, ["value:i64"]⟩
def after : Definition := {before with fields := ["half:i64", "spare:i64"]}

def fits (w : Word) : Prop := -(2^63 : Int) ≤ 2*w.toInt ∧ 2*w.toInt < 2^63
instance (w : Word) : Decidable (fits w) := inferInstanceAs (Decidable (_ ∧ _))

def double (w : Word) : Word := w + w

/-- Make the successful checked-i64 domain explicit. Outside it this common
    API refuses construction. Moving a possible overflow to read would be a
    different API if construction can be observed independently. -/
def contract (_ : Surface) : Meaning := ⟨fun x => if fits x then some (double x) else none⟩

structure StoredValue where
  value : Word

structure StoredHalf where
  half : { w : Word // fits w }
  spare : Word

def old : Package StoredValue where
  surface := before.publicView
  body := ⟨fun x => if fits x then some ⟨double x⟩ else none,
    fun _ s => some s.value, fun _ => none⟩
  model := StoredValue.value

def new : Package StoredHalf where
  surface := after.publicView
  body := ⟨fun x => if h : fits x then some ⟨⟨x,h⟩,0⟩ else none,
    fun _ s => if fits s.half.val then some (double s.half.val) else none, fun _ => none⟩
  model s := double s.half.val

theorem oldValid : Implements old.body (contract old.surface) old.model := by
  constructor
  · intro x; by_cases h : fits x <;> simp [old, contract, h]
  · intros; rfl

theorem newValid : Implements new.body (contract new.surface) new.model := by
  constructor
  · intro x; by_cases h : fits x <;> simp [new, contract, h]
  · intro _ s; simp [new, s.half.property]

def app : Principal := ⟨1,2⟩
def requirement : Edge := ⟨app, 0, before.publicView⟩
def newEdge : Edge := ⟨app, 0, after.publicView⟩

def client : Code := .make (.literal 21) (.read .left 0 (.ret (.reg 0)))

theorem oldLink : Linked requirement requirement old contract client :=
  ⟨by decide, rfl, oldValid⟩

/-- This subproof only transports the original client admission. The new
    package really has a different Lean state type and a new body proof. -/
theorem reused : Linked requirement newEdge new contract client :=
  reuse oldLink rfl newValid

theorem behaviour :
    before.fields ≠ after.fields ∧ before.publicView = after.publicView ∧
    run old.body false [] [] client = ([],some 42) ∧
    run new.body false [] [] client = ([],some 42) := by decide

theorem anyClient (p : Code) (ws : List Word) (os : List StoredValue) (ns : List StoredHalf)
    (related : os.map old.model = ns.map new.model)
    (ok : check app before.publicView ws.length os.length p = true) :
    run old.body false ws os p = run new.body false ws ns p :=
  opacity oldValid newValid (by decide : app ≠ before.publicView.owner) p ws os ns related ok

/-- The surviving r2-p13 two-field source constructs without checking
    doubling, then uses checked i64 addition in read. Replay that behaviour
    separately for the actual unchanged client; it supplies half = 21. -/
structure UnrestrictedHalf where
  half : Word
  spare : Word

def deferredRead : Body UnrestrictedHalf :=
  ⟨fun x => some ⟨x,0⟩, fun _ s => if fits s.half then some (double s.half) else none,
    fun _ => none⟩

theorem fixtureReuse (alreadyChecked : admit requirement requirement client = true) :
    admit requirement newEdge client = true ∧
    run old.body false [] [] client = ([],some 42) ∧
    run deferredRead false [] [] client = ([],some 42) :=
  ⟨alreadyChecked, by decide, by decide⟩

/-- No decoder can give a normally constructed object the public factory's
    failing outcome. This excludes the unrestricted revised source from that
    stronger link contract even though the original client still checks. -/
theorem deferredRefused (decode : UnrestrictedHalf → Word) :
    ¬ Implements deferredRead (contract after.publicView) decode := by
  intro h
  have eq := h.make 0x7fffffffffffffff
  have failure : (contract after.publicView).make 0x7fffffffffffffff = none := by decide
  rw [failure] at eq
  contradiction

/-- A client that constructs an overflowing half and never reads it can
    distinguish early from deferred overflow in the unrestricted APIs. -/
def makeOnly : Code := .make (.literal 0x7fffffffffffffff) (.ret (.literal 1))
example : run old.body false [] [] makeOnly = ([],none) ∧
    run deferredRead false [] [] makeOnly = ([],some 1) := by decide

/-- Same labels from a different authenticated domain do not match this import. -/
def impostor : Definition := {after with owner := ⟨2,3⟩}
example : admit requirement ⟨app,0,impostor.publicView⟩ client = false := by decide
example : admit requirement {newEdge with slot := 1} client = false := by decide
example : admit requirement {newEdge with consumer := ⟨1,4⟩} client = false := by decide
example : admit requirement {newEdge with provider := {after.publicView with law := 5}} client = false := by decide
example : admit requirement {newEdge with provider := {after.publicView with left := 12}} client = false := by decide
example : admit requirement {newEdge with provider := {after.publicView with semantics := 2}} client = false := by decide
example : check app before.publicView 0 2 (.useLaw 0 1 (.ret (.literal 0))) = false := by decide
example : check app before.publicView 0 0 (.useLaw 0 0 (.ret (.literal 0))) = false := by decide

example : admit requirement {newEdge with provider := {after.publicView with model := 7}} client = false := by decide

/-- The same type of arithmetic failure reached after output keeps its prefix. -/
example : run old.body false [] [] (.emit (.literal 9)
    (.make (.literal 0x7fffffffffffffff) (.ret (.literal 1)))) = ([9],none) := by decide

#print axioms reused
#print axioms anyClient
#print axioms behaviour
#print axioms fixtureReuse
#print axioms deferredRefused
end Vva.Sealed.Even
