import CallRules

/-! A pure, first-order client fragment over one immutable sealed type.
    Authentication supplies principals and a checked import edge. Identity
    atoms below stand for exact structural equality after authentication. -/
namespace Vva.Sealed

structure Principal where
  domain : Nat
  unit : Nat
  deriving DecidableEq, Repr

structure Surface where
  owner : Principal
  typeDecl : Nat
  factory : Nat
  left : Nat
  right : Nat
  model : Nat
  law : Nat
  semantics : Nat
  deriving DecidableEq, Repr

structure Edge where
  consumer : Principal
  slot : Nat
  provider : Surface
  deriving DecidableEq, Repr

inductive Side | left | right deriving DecidableEq, Repr
inductive Access | construct | project | matchTag | image deriving DecidableEq, Repr

/-- Every typed representation access has this test, including intermediate
    segments of a place. Its principal is the admitted body's, never an operand. -/
def permits (bodyOwner definingOwner : Principal) (_ : Access) : Bool :=
  decide (bodyOwner = definingOwner)

inductive Term
  | literal (w : Word)
  | reg (i : Nat)
  | xor (l r : Term)
  deriving Repr

def Term.inScope (n : Nat) : Term → Bool
  | .literal _ => true
  | .reg i => i < n
  | .xor l r => l.inScope n && r.inScope n

def Term.value (ws : List Word) : Term → Word
  | .literal w => w
  | .reg i => ws[i]?.getD 0
  | .xor l r => l.value ws ^^^ r.value ws

/-- Registers and opaque values use separate de Bruijn indices. A proof use
    asks for agreement of left(a) and right(b) at this program point. -/
inductive Code
  | ret (v : Term)
  | emit (v : Term) (next : Code)
  | make (input : Term) (next : Code)
  | read (which : Side) (object : Nat) (next : Code)
  | ifZero (v : Term) (yes no : Code)
  | useLaw (a b : Nat) (next : Code)
  | privateOp (op : Access)
  deriving Repr

def check (principal : Principal) (api : Surface) (nw nh : Nat) : Code → Bool
  | .ret v => v.inScope nw
  | .emit v k => v.inScope nw && check principal api nw nh k
  | .make v k => v.inScope nw && check principal api nw (nh+1) k
  | .read _ i k => decide (i < nh) && check principal api (nw+1) nh k
  | .ifZero v y n => v.inScope nw && check principal api nw nh y && check principal api nw nh n
  | .useLaw a b k => decide (a < nh ∧ a = b) && check principal api nw nh k
  | .privateOp op => permits principal api.owner op

/-- A requirement pins the actual consumer, import slot, nominal owner, type,
    exports and proposition. The two edges come from independent inputs. -/
def admit (required resolved : Edge) (client : Code) : Bool :=
  decide (required = resolved ∧ required.consumer ≠ resolved.provider.owner) &&
    check required.consumer resolved.provider 0 0 client

structure Body (Rep : Type) where
  make : Word → Option Rep
  read : Side → Rep → Option Word
  inspect : Access → Option Word

/-- Partial construction has an observable failure. Both readers of an
    admitted immutable state must return the same public model word. -/
structure Meaning where
  make : Word → Option Word

structure Implements (p : Body S) (m : Meaning) (decode : S → Word) : Prop where
  make : ∀ x, (p.make x).map decode = m.make x
  read : ∀ side s, p.read side s = some (decode s)

structure Package (S : Type) where
  surface : Surface
  body : Body S
  model : S → Word

/-- Evidence is indexed by the *selected body* and the fixed public meaning
    of its law. A checked old body cannot be supplied for a different one. -/
structure Linked (req actual : Edge) (p : Package S) (laws : Surface → Meaning) (c : Code) : Prop where
  admitted : admit req actual c = true
  binding : actual.provider = p.surface
  evidence : Implements p.body (laws p.surface) p.model

/-- A failed client retains the public words it emitted before the failure. -/
abbrev Observation := List Word × Option Word

def nextValue (x : Option α) (k : α → Observation) : Observation :=
  match x with | some v => k v | none => ([], none)

/-- With auditing enabled a law use actually calls both readers. Normal
    execution erases it. Each code branch evaluates concrete owner bodies. -/
def run (p : Body S) (audit : Bool) (ws : List Word) (hs : List S) : Code → Observation
  | .ret v => ([], some (v.value ws))
  | .emit v k => let (trace,result) := run p audit ws hs k; (v.value ws :: trace, result)
  | .make v k => nextValue (p.make (v.value ws)) fun s => run p audit ws (s :: hs) k
  | .read side i k => nextValue hs[i]? fun s =>
      nextValue (p.read side s) fun w => run p audit (w :: ws) hs k
  | .ifZero v y n => if v.value ws = 0 then run p audit ws hs y else run p audit ws hs n
  | .useLaw a b k =>
      if audit then
        nextValue hs[a]? fun l => nextValue hs[b]? fun r =>
          nextValue (p.read .left l) fun x => nextValue (p.read .right r) fun y =>
            if x = y then run p audit ws hs k else ([], none)
      else run p audit ws hs k
  | .privateOp op => ([], p.inspect op)

def abstractBody (m : Meaning) : Body Word :=
  ⟨m.make, fun _ w => some w, fun _ => none⟩

/-- At every admitted use the two actual calls terminate with one value.
    This local result also applies on runs whose continuation later fails. -/
theorem lawAtUse {S : Type} {p : Body S} {decode : S → Word} {m : Meaning} (h : Implements p m decode) (hs : List S) (atUse : a < hs.length ∧ a = b) :
    ∃ s w, hs[a]? = some s ∧ hs[b]? = some s ∧
      p.read .left s = some w ∧ p.read .right s = some w := by
  obtain ⟨valid, rfl⟩ := atUse
  exact ⟨hs[a], decode hs[a], List.getElem?_eq_getElem valid,
    List.getElem?_eq_getElem valid, h.read .., h.read ..⟩

/-- Every reached proof use has concrete successful reader calls on the same
    object. A later failure cannot conceal an invalid earlier law use. -/
def ValidUses (p : Body S) (ws : List Word) (hs : List S) : Code → Prop
  | .ret _ | .privateOp _ => True
  | .emit _ k => ValidUses p ws hs k
  | .make v k => ∀ s, p.make (v.value ws) = some s → ValidUses p ws (s :: hs) k
  | .read side i k => ∀ s w, hs[i]? = some s → p.read side s = some w →
      ValidUses p (w :: ws) hs k
  | .ifZero v y n =>
      if v.value ws = 0 then ValidUses p ws hs y else ValidUses p ws hs n
  | .useLaw a b k =>
      (∃ s w, hs[a]? = some s ∧ hs[b]? = some s ∧
        p.read .left s = some w ∧ p.read .right s = some w) ∧ ValidUses p ws hs k

theorem validUses {S : Type} {p : Body S} {decode : S → Word} {m : Meaning}
    (h : Implements p m decode) (c : Code) (ws : List Word) (hs : List S)
    (ok : check principal api ws.length hs.length c = true) : ValidUses p ws hs c := by
  induction c generalizing ws hs with
  | ret | privateOp => trivial
  | emit _ k ih => exact ih ws hs (Bool.and_eq_true_iff.mp ok).2
  | make _ k ih => exact fun s _ => ih ws (s :: hs) (Bool.and_eq_true_iff.mp ok).2
  | read _ _ k ih => exact fun _ w _ _ => ih (w :: ws) hs (Bool.and_eq_true_iff.mp ok).2
  | ifZero v y n iy ino =>
    obtain ⟨hy, hn⟩ := Bool.and_eq_true_iff.mp ok
    unfold ValidUses
    split
    · exact iy ws hs (Bool.and_eq_true_iff.mp hy).2
    · exact ino ws hs hn
  | useLaw a b k ih =>
    obtain ⟨pre,hk⟩ := Bool.and_eq_true_iff.mp ok
    exact ⟨lawAtUse h hs (of_decide_eq_true pre), ih ws hs hk⟩

/-- Simulation for every finite program, incoming word environment and list
    of immutable owner values. Both sides execute their own bodies. -/
theorem simulation {S : Type} {p : Body S} {decode : S → Word} {m : Meaning} (h : Implements p m decode) (outside : principal ≠ api.owner)
    (audit : Bool) (c : Code) (ws : List Word) (hs : List S)
    (ok : check principal api ws.length hs.length c = true) :
    run p audit ws hs c = run (abstractBody m) false ws (hs.map decode) c := by
  induction c generalizing ws hs with
  | ret => rfl
  | emit v k ih =>
    simp only [run, ih ws hs (Bool.and_eq_true_iff.mp ok).2]
  | make v k ih =>
    have hk := (Bool.and_eq_true_iff.mp ok).2
    have hm := h.make (v.value ws)
    cases he : p.make (v.value ws) with
    | none => simp [he] at hm; simp [run, nextValue, he, abstractBody, ← hm]
    | some s =>
      simp [he] at hm
      simpa [run, nextValue, he, abstractBody, ← hm] using ih ws (s :: hs) hk
  | read side i k ih =>
    obtain ⟨hi, hk⟩ := Bool.and_eq_true_iff.mp ok
    have bound : i < hs.length := of_decide_eq_true hi
    have found := List.getElem?_eq_getElem bound
    simpa [run, nextValue, List.getElem?_map, found, h.read, abstractBody] using
      ih (decode hs[i] :: ws) hs hk
  | ifZero v y n iy ineg =>
    obtain ⟨hy, hn⟩ := Bool.and_eq_true_iff.mp ok
    have yes := (Bool.and_eq_true_iff.mp hy).2
    by_cases hv : v.value ws = 0
    · simpa only [run, if_pos hv] using iy ws hs yes
    · simpa only [run, if_neg hv] using ineg ws hs hn
  | useLaw a b k ih =>
    obtain ⟨pre, hk⟩ := Bool.and_eq_true_iff.mp ok
    obtain ⟨s,w,ha,hb,hl,hr⟩ := lawAtUse h hs (of_decide_eq_true pre)
    cases audit <;> simpa [run, nextValue, ha, hb, hl, hr] using ih ws hs hk
  | privateOp op => simp [check, permits, outside] at ok

private theorem initial (link : Linked req actual p laws c) :
    req.consumer ≠ p.surface.owner ∧ check req.consumer p.surface 0 0 c = true := by
  obtain ⟨same, ok⟩ := Bool.and_eq_true_iff.mp link.admitted
  have h := of_decide_eq_true same
  exact ⟨link.binding ▸ h.2, link.binding ▸ ok⟩

theorem linkedUses (link : Linked req edge p laws c) : ValidUses p.body [] [] c :=
  validUses link.evidence c [] [] (initial link).2

theorem linkLawPreservation (link : Linked req edge p laws c) :
    run p.body true [] [] c = run p.body false [] [] c := by
  obtain ⟨outside, ok⟩ := initial link
  exact (simulation link.evidence outside true c [] [] ok).trans
    (simulation link.evidence outside false c [] [] ok).symm

/-- Distinct representation types, equal models of the initial handles, and
    a common abstract API. All finite clients may branch on previous reads. -/
theorem opacity {P Q : Type} {p : Body P} {q : Body Q} {dp : P → Word} {dq : Q → Word} {m : Meaning} (hp : Implements p m dp) (hq : Implements q m dq)
    (outside : principal ≠ api.owner) (c : Code) (ws : List Word)
    (ps : List P) (qs : List Q) (related : ps.map dp = qs.map dq)
    (ok : check principal api ws.length ps.length c = true) :
    run p false ws ps c = run q false ws qs c := by
  have len : ps.length = qs.length := by simpa using congrArg List.length related
  exact (simulation hp outside false c ws ps ok).trans
    (related ▸ (simulation hq outside false c ws qs (len ▸ ok))).symm

theorem linkedOpacity (old : Linked req edge p laws c) (new : Linked req edge q laws c) :
    run p.body false [] [] c = run q.body false [] [] c := by
  obtain ⟨outside, ok⟩ := initial old
  have same := old.binding.symm.trans new.binding
  have fresh : Implements q.body (laws p.surface) q.model := same ▸ new.evidence
  exact opacity old.evidence fresh outside c [] [] [] rfl ok

/-- The same checked client can be installed on a second provider. The
    linker reruns exact-body evidence and boundary binding, not client check. -/
theorem reuse (old : Linked req edge p laws c) (same : p.surface = q.surface)
    (fresh : Implements q.body (laws q.surface) q.model) : Linked req edge q laws c :=
  ⟨old.admitted, old.binding.trans same, fresh⟩

#print axioms lawAtUse
#print axioms simulation
#print axioms opacity
#print axioms linkedUses
#print axioms linkedOpacity
#print axioms linkLawPreservation
#print axioms reuse
end Vva.Sealed
