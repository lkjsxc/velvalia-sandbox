import IRStepSafety
import PointBinding
import VectorBinding

/-! The file/site bindings export concrete safety without an additional
    hypothesis about a path, numeric representation, or backing identity. -/
namespace Vva.PointBinding
open IRStep

theorem bound_concrete (cert : Certificate) (rows : List String) (site : Site)
    (h : bind cert rows site = true) :
    ∃ p, decodeProgram rows site.function = some p ∧ IRStepConcrete.ExecutionSafe p := by
  obtain ⟨_,_,p,hp,_,ok⟩ := bound cert rows site h
  exact ⟨p,hp,IRStepConcrete.verified_concrete_safety ok⟩

#print axioms bound_concrete
end Vva.PointBinding

namespace Vva.VectorBinding

theorem bound_concrete (cert : Binding) (rows : List String) (site : PushSite)
    (runtime : List String) (text : AllocatorRefinement.NativeText)
    (h : bind cert rows site runtime text = true) :
    ∃ p, IRStep.decodeProgram rows site.function = some p ∧ IRStepConcrete.ExecutionSafe p ∧
      ∀ cut s, PointFacts.Reach (IRStepConcrete.Start p cut) (IRStepConcrete.Edge p) site.pc s →
        IRStepConcrete.PushReady s site.descriptor site.receiver site.argument := by
  obtain ⟨_,_,_,_,_,_,p,hp,matched,ok⟩ := bound cert rows site runtime text h
  refine ⟨p,hp,IRStepConcrete.verified_concrete_safety ok,?_⟩
  intro cut s path
  exact IRStepConcrete.push_ready_reflect
    (actual_site matched ok (IRStepConcrete.reachable_refines path)).2

#print axioms bound_concrete
end Vva.VectorBinding
