/-! Shared obligation and evidence vocabulary.

An `Obligation` describes a claim: its selected artifacts, projection,
semantic vocabulary, closed claim constructor, quantifier domain, observable
and structured premises, together with the exact Lean proposition the claim
means. Presence of an obligation authorizes nothing.

Three evidence kinds stay distinct types:

* `InternalProved o` carries a kernel-checked `ProofEvidence o`, hence an
  actual proof of `Claim o`.
* `ExternalAttested o` records that a configured external executable reported
  success over an exact staged request. It carries no proof term, and no
  function turns it into `InternalProved` (`external_not_internal`).
* `AdmissionEvidence` records checker admission of a program. It is not
  indexed by an obligation and is never accepted for refinement or
  equivalence (`admission_not_accepted`).

This module is unrelated to the existing `Obligation` proof family used by
other formal suites and does not repurpose it. -/
namespace Vva.Evidence

inductive ProjectionTag where
  | scalarDirectCallClosure
  | semByteWholeFunctionLocated
  | wholeFunctionPair
  deriving DecidableEq, Repr

inductive VocabularyTag where
  | sourceCheckedI64
  | checkedI64X86Frame
  | boundedLaw
  deriving DecidableEq, Repr

inductive ClaimKind where
  | scalarReturnLaw
  | signedResultRange
  | finiteTransitionLaw
  | semByteRefinement
  | equivalence
  deriving DecidableEq, Repr

inductive Domain where
  | words (bits : Nat)
  deriving DecidableEq, Repr

/-- Universal and finite domains are different constructors; one never
stands for the other. `unselected` describes an obligation whose selected
function does not decode: it names no domain, and its claim has no evidence. -/
inductive Quantifiers where
  | universal (count : Nat) (domain : Domain) (allValidInitialStates : Bool)
  | finite (cases : Nat)
  | unselected
  deriving DecidableEq, Repr

inductive ObservableTag where
  | returnedValue
  | returnedOrLocatedOverflowWithFrame
  | normalResultRange
  | finiteState
  deriving DecidableEq, Repr

inductive PremiseTag where
  | entryAfterSetup
  | boundedDomain
  | admittedSelection
  deriving DecidableEq, Repr

inductive ArtifactRole where
  | canonicalIR
  | functionBytes
  | image
  | packet
  | trapAnchor
  | sourceProvenance
  deriving DecidableEq, Repr

structure Artifact where
  role : ArtifactRole
  identity : List Nat
  deriving DecidableEq, Repr

structure Obligation where
  version : Nat
  selection : List Nat
  functionId : Nat
  projection : ProjectionTag
  vocabulary : VocabularyTag
  claim : ClaimKind
  quantifiers : Quantifiers
  observable : ObservableTag
  premises : List PremiseTag
  artifacts : List Artifact
  /-- The exact meaning of the claim. A name or tag is not its meaning. -/
  statement : Prop

def Claim (o : Obligation) : Prop := o.statement

/-- A kernel-checked proof of the obligation's claim, kept in `Prop`. -/
structure ProofEvidence (o : Obligation) : Prop where
  proof : Claim o

inductive Method where
  | leanKernel
  | builtinSignedRange
  deriving DecidableEq, Repr

/-- Internal evidence carries an actual proof. -/
structure InternalProved (o : Obligation) where
  method : Method
  evidence : ProofEvidence o

/-- An external tool's success over an exact staged request: data only. -/
structure ExternalAttested (o : Obligation) where
  executable : List Nat
  arguments : List (List Nat)
  input : List Nat
  marker : List Nat
  status : Nat

/-- Checker admission of a selected program: not a behavioral relation. -/
structure AdmissionEvidence where
  program : List Nat
  functionId : Nat
  deriving DecidableEq, Repr

inductive Evidence (o : Obligation) where
  | internal (e : InternalProved o)
  | external (e : ExternalAttested o)
  | admitted (e : AdmissionEvidence)

/-- Acceptance for refinement and equivalence claims. Admission never enters
this branch; an external attestation is accepted only as itself. -/
def AcceptsRefinement {o : Obligation} : Evidence o → Prop
  | .internal _ => True
  | .external _ => True
  | .admitted _ => False

/-- The acceptance kinds a consumer can observe. -/
inductive AcceptedKind where
  | internalChecked
  | externalAttested
  deriving DecidableEq, Repr

def acceptedKind {o : Obligation} : Evidence o → Option AcceptedKind
  | .internal _ => some .internalChecked
  | .external _ => some .externalAttested
  | .admitted _ => none

theorem internal_sound {o : Obligation} (e : InternalProved o) : Claim o := e.evidence.proof

theorem admission_not_accepted {o : Obligation} (a : AdmissionEvidence) :
    ¬ AcceptsRefinement (Evidence.admitted (o := o) a) := id

theorem admission_no_kind {o : Obligation} (a : AdmissionEvidence) :
    acceptedKind (Evidence.admitted (o := o) a) = none := rfl

theorem external_kind {o : Obligation} (e : ExternalAttested o) :
    acceptedKind (Evidence.external e) = some .externalAttested := rfl

/-- A marker-only attestation exists even for a false claim, so no function
can mint internal evidence from external success. -/
theorem external_not_internal
    (mint : ∀ o : Obligation, ExternalAttested o → InternalProved o) : False := by
  let o : Obligation :=
    ⟨1, [], 0, .wholeFunctionPair, .boundedLaw, .equivalence, .finite 0, .finiteState, [], [], False⟩
  exact (mint o ⟨[], [], [], [], 0⟩).evidence.proof

end Vva.Evidence
