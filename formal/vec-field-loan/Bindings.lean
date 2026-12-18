import VecFieldIR

namespace VecFieldLoanChecks

open VecFieldBinding VecFieldLoan

def positive := select Push.rows 4

def rows := (positive.map (·.rows)).getD []

def incoming := selectIncoming Incoming.rows

def incomingRows := (incoming.map (·.rows)).getD []

theorem accepted : verdict Push.rows 4 = some true := by decide

theorem exact_sites : rows[4]? = some (.fieldBorrow 2 0) ∧
    rows[5]? = some (.intrinsic "vec_push" 3 [2, 1]) ∧
    (positive.bind (·.callee.ops[5]?)) = some ["@21:9", "intrinsic", "3", "\"vec_push\"", "2", "1"] := by
  decide

theorem straight_line_control : controlEdges rows = some [] := by decide

theorem borrow_push_edge : (∀ pred, Edge rows [] pred 5 ↔ pred = 4) ∧
    (∀ succ, Edge rows [] 4 succ → succ = 5) := by
  have shape : admits rows 4 2 0 = true := by decide
  exact ⟨(protected_consumer straight_line_control shape).2,
    fun _ edge => unique_outgoing straight_line_control exact_sites.1 edge⟩

theorem caller_discharges :
    positive.map (fun chosen => ownerExit chosen.table chosen.callee) = some true := by decide

-- `some false` requires successful extraction of the projected borrow and its
-- typed owner before a negative verdict can count.
theorem replacement : verdict Replace.rows 4 = some false := by decide
theorem wrong_receiver : verdict WrongReceiver.rows 4 = some false := by decide
theorem forwarded : verdict Forward.rows 4 = some false := by decide
theorem bypassed : verdict Bypass.rows 4 = some false := by decide
theorem dormant : verdict Dormant.rows 5 = some false := by decide

theorem incoming_branch_sites : (incoming.map (fun chosen => (chosen.site, chosen.callee.ops.take 7))) =
    some (4, [["@20:5", "intrinsic", "5", "\"vec_new\""], ["@21:5", "if", "2"],
      ["@22:9", "borrow", "3", "mut", "5"], ["@23:5", "else"],
      ["@24:9", "borrow", "3", "mut", "0", "deref", "field", "0"], ["@25:5", "end"],
      ["@26:5", "intrinsic", "4", "\"vec_push\"", "3", "1"]]) := by decide

theorem incoming_bypass :
    controlEdges incomingRows = some [(1, 4), (3, 6)] ∧
    Edge incomingRows [(1, 4), (3, 6)] 3 6 ∧
    (incoming.map (fun chosen => admits chosen.rows chosen.site 3 0)) = some false := by
  exact ⟨by decide, Edge.jump (by decide), by decide⟩

theorem no_else :
    StructuredControl.edges [.if_, .plain, .end, .plain] = some [(0, 3)] := by decide

theorem checked_loop_edges :
    loopEdges TargetedLoop.rows = some [(15, 2), (13, 16), (14, 3), (10, 13), (11, 2)] := by decide

theorem nested_loop_transfers :
    StructuredControl.edges
      [.loop, .loop, .if_, .continue 1, .else_, .break 1, .end, .break 0, .end, .end, .plain] =
      some [(9, 1), (5, 10), (8, 2), (7, 9), (2, 5), (4, 7), (3, 1)] := by decide

theorem malformed_control :
    StructuredControl.edges [.else_] = none ∧
    StructuredControl.edges [.if_, .else_, .else_, .end] = none ∧
    StructuredControl.edges [.loop, .else_, .end] = none ∧
    StructuredControl.edges [.loop, .if_, .continue 1, .end, .end] = none ∧
    StructuredControl.edges [.end] = none ∧ StructuredControl.edges [.loop] = none := by decide

theorem parent_and_payload_conflict :
    Origin.overlaps ⟨1, []⟩ ⟨1, [0]⟩ = true ∧ Origin.overlaps ⟨1, [0]⟩ ⟨4, []⟩ = false := by decide

theorem concrete_transfer :
    (do
      let whole ← borrowOwner 1 [] (.available ([] : List Nat))
      let field ← borrowField 1 [⟨4, []⟩] rows 4 2 0 whole
      let .resumed afterPush ← push true 42 field | none
      let available ← endCall afterPush
      let (payload, emptyOwner) ← movePayload available
      let finished ← dropShell emptyOwner
      pure (payload, normalReturn finished)) = some ([42], true) := by decide

end VecFieldLoanChecks
