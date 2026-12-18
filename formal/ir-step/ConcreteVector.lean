import BaseProof
import RefreshProof
import IRStepConcreteRun
import IRStepRefineBindings

/-! The two actual selected vector programs inherit the same universal
    theorem, and the proof-carrying driver checks nonvacuity and refusal
    at the initial allocation and at the first growth boundary. -/
set_option maxRecDepth 65536
set_option maxHeartbeats 40000000
namespace ConcreteVector
open Vva Vva.IRStepConcrete Vva.PointFacts

theorem safety : ExecutionSafe BaseProof.p := by
  obtain ⟨q,hq,safe,_⟩ := Vva.VectorBinding.bound_concrete BaseProof.cert BaseIR.rows BaseProof.site
    VectorInputs.baseline VectorInputs.text BaseProof.verified
  rw [BaseProof.decodedModel] at hq
  cases hq
  exact safe

theorem refreshSafety : ExecutionSafe RefreshProof.p := by
  obtain ⟨q,hq,safe,_⟩ := Vva.VectorBinding.bound_concrete RefreshProof.cert RefreshIR.rows RefreshProof.site
    VectorInputs.baseline VectorInputs.text RefreshProof.verified
  rw [RefreshProof.decodedModel] at hq
  cases hq
  exact safe

def initial (p : IRStep.Program) : Concrete := ⟨entrySlots p,none,false,.running⟩
theorem entryBase : Start BaseProof.p 0 0 (initial BaseProof.p) :=
  ⟨rfl,Entry.vector (by decide)⟩
theorem entryRefresh : Start RefreshProof.p 0 0 (initial RefreshProof.p) :=
  ⟨rfl,Entry.vector (by decide)⟩

def baseResult := (advance BaseProof.p {} 1024 0 (initial BaseProof.p)).val
def refreshResult := (advance RefreshProof.p {} 1024 0 (initial RefreshProof.p)).val
def firstFailed := (advance BaseProof.p {failAt := some 0} 1024 0 (initial BaseProof.p)).val
def growthFailed := (advance BaseProof.p {failAt := some 4} 1024 0 (initial BaseProof.p)).val

theorem basePath : Reach (Start BaseProof.p 0) (Edge BaseProof.p) baseResult.1 baseResult.2 :=
  advance_reachable {} 1024 (.entry entryBase)
theorem refreshPath : Reach (Start RefreshProof.p 0) (Edge RefreshProof.p) refreshResult.1 refreshResult.2 :=
  advance_reachable {} 1024 (.entry entryRefresh)
theorem firstFailedPath : Reach (Start BaseProof.p 0) (Edge BaseProof.p) firstFailed.1 firstFailed.2 :=
  advance_reachable {failAt := some 0} 1024 (.entry entryBase)
theorem growthFailedPath : Reach (Start BaseProof.p 0) (Edge BaseProof.p) growthFailed.1 growthFailed.2 :=
  advance_reachable {failAt := some 4} 1024 (.entry entryBase)

theorem returns45 : baseResult.2.outcome = .returned 45 := by decide
theorem returns15 : refreshResult.2.outcome = .returned 15 := by decide
theorem firstAllocationTraps : firstFailed.2.outcome = .trapped .allocation := by decide
theorem growthAllocationTraps : growthFailed.2.outcome = .trapped .allocation ∧
    growthFailed.2.backing.map (fun b => b.words) = some [0,1,2,3] ∧
    growthFailed.2.backing.map (fun b => b.address) = some 1024 := by decide

#print axioms safety
#print axioms refreshSafety
#print axioms basePath
#print axioms refreshPath
#print axioms firstFailedPath
#print axioms growthFailedPath
#print axioms returns45
#print axioms returns15
#print axioms firstAllocationTraps
#print axioms growthAllocationTraps
end ConcreteVector
