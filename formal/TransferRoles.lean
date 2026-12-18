import BoundsFacts

/-! The return row of the bounded loop. Standalone row decoding is generated
from tools/ir-effects.table together with the kernel's invalidation, so no
second hand-written decoder restates it here. -/
namespace Vva.Bounds.Audit
open Input

theorem exitRoles (tys : List Nat) (r : String) :
    exitTransfer tys ["return", r] =
      (do let result ← decimal r.toList
          guard (tys[result]? == some 3)
          return .forget [result]) := by rfl

#print axioms exitRoles
end Vva.Bounds.Audit
