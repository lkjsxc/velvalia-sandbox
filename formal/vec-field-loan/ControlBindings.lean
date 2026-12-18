import Bindings
import ControlObservations

namespace ControlBindings

open ControlMap ControlObservations

private def agrees (rows : List VecFieldLoan.Row) (edges : List CheckerEdge)
    (jumps : List (Option Nat)) : Bool :=
  let ops := rows.map VecFieldLoan.Row.controlOp
  match StructuredControl.jumps ops with
  | none => false
  | some decoded =>
      let sites := List.range ops.length
      edges.map some == sites.map (checkerAt decoded) &&
      jumps == sites.map (interpreterJump decoded) && coversMap ops jumps edges

theorem push_maps : agrees VecFieldLoanChecks.rows pushEdges pushJumps = true := by decide

theorem protected_entry :
    ∀ jumps : List (StructuredControl.Jump (VecFieldLoanChecks.rows.map VecFieldLoan.Row.controlOp)),
    ∀ pred, 5 ∈ interpreterAt jumps pred → pred = 4 := by
  intro jumps
  have admitted : VecFieldLoan.admits VecFieldLoanChecks.rows 4 2 0 = true := by decide
  exact (vec_adjacency admitted jumps).2

theorem incoming_maps : agrees VecFieldLoanChecks.incomingRows incomingEdges incomingJumps = true := by
  decide

theorem targeted_maps :
    (VecFieldBinding.probeRows TargetedLoop.rows).map (fun rows => agrees rows targetedEdges targetedJumps) =
      some true := by decide

theorem sentinel_maps :
    (VecFieldBinding.probeRows Sentinel.rows).map (fun rows => agrees rows sentinelEdges sentinelJumps) =
      some true ∧ sentinelJumps[2]? = some (some 5) ∧ sentinelEdges[2]? = some (.reset 5) ∧
      sentinelEdges[5]? = none := by decide

/-- Both engines run this path on the linear-owner fixture. Removing the
    checker edge while retaining the interpreter's jump must fail coverage. -/
theorem missing_reachable_edge :
    incomingEdges[3]? = some (.jump 6) ∧ incomingJumps[3]? = some (some 6) ∧
    coversMap (VecFieldLoanChecks.incomingRows.map VecFieldLoan.Row.controlOp)
      incomingJumps (incomingEdges.set 3 .stop) = false := by decide

end ControlBindings
