import BaseProof
import IRStepConcreteRun
import IRStepRefineBindings

/-! Compiled against a fresh quotation and the original positive binding
    proof from the combined replay. The execution witness is not a premise
    of the universal result. -/
set_option maxRecDepth 65536
set_option maxHeartbeats 40000000
namespace ConcretePoint
open Vva Vva.IRStepConcrete Vva.PointFacts

def p : IRStep.Program := (IRStep.decodeProgram Base.rows BaseProof.site.function).getD ⟨.point,[],[]⟩
theorem decoded : IRStep.decodeProgram Base.rows BaseProof.site.function = some p := by decide

theorem safety : ExecutionSafe p := by
  obtain ⟨q,hq,safe⟩ := Vva.PointBinding.bound_concrete BaseProof.cert Base.rows
    BaseProof.site BaseProof.verified
  rw [decoded] at hq
  cases hq
  exact safe

def desc : Slice := ⟨⟨⟨⟨1,0⟩,[],.shared,1000⟩,0⟩,2,[20,22]⟩
def initial : Concrete := ⟨((entrySlots p).set 0 (some (.slice desc))).set 1
  (some (.word .usize 2 .plain)),none,false,.running⟩

theorem entry : Start p 2 0 initial := by
  refine ⟨rfl,?_⟩
  exact Entry.point desc 2 (by decide) rfl (by decide) (by decide) rfl

def result := (advance p {} 256 0 initial).val
theorem path : Reach (Start p 2) (Edge p) result.1 result.2 :=
  advance_reachable {} 256 (.entry entry)
theorem returns42 : result.2.outcome = .returned 42 := by decide

#print axioms decoded
#print axioms safety
#print axioms path
#print axioms returns42
end ConcretePoint
