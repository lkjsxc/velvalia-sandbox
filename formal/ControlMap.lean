import StructuredControl
import VecFieldLoan

namespace ControlMap

open StructuredControl

/-- The checker retains the action of a control edge. Only target PCs are
    compared here: its Reset state and the interpreter state are different. -/
inductive CheckerEdge where
  | next | branch (alternative : Nat) | jump (target : Nat) | reset (target : Nat) | stop
  deriving DecidableEq

def CheckerEdge.targets (pc : Nat) : CheckerEdge → List Nat
  | .next => [pc + 1]
  | .branch target => [pc + 1, target]
  | .jump target | .reset target => [target]
  | .stop => []

private def sourceOp : Source ops → Op
  | .if_ _ => .if_
  | .else_ _ => .else_
  | .backedge _ => .end
  | @Source.break _ depth _ => .break depth
  | @Source.continue _ depth _ => .continue depth

private theorem source_row (source : Source ops) : ops[source.pc]? = some (sourceOp source) := by
  cases source <;> exact Mark.row _

private def checkerJump (jump : Jump ops) : CheckerEdge :=
  let target := jump.target.anchor + 1
  match jump.source with
  | .if_ _ => .branch target
  | .else_ _ => .jump target
  | _ => .reset target

private def defaultEdge (pc : Nat) : Op → CheckerEdge
  | .loop => .reset (pc + 1)
  | .stop => .stop
  | _ => .next

private def atSite (jumps : List (Jump ops)) (pc : Nat) : Option (Jump ops) :=
  jumps.find? (fun jump => jump.source.pc == pc)

private theorem atSite_found {jumps : List (Jump ops)} (found : atSite jumps pc = some jump) :
    jump ∈ jumps ∧ jump.source.pc = pc := by
  exact ⟨List.mem_of_find?_eq_some found, beq_iff_eq.mp (List.find?_some (p := fun (j : Jump ops) => j.source.pc == pc) found)⟩

/-- A reverse update trace implements the last write to each checker cell. The
    delimiter scan supplies precisely the writes shared with control_jumps;
    loop entry and Stop have checker-only writes at their own rows. -/
def checkerAt (jumps : List (Jump ops)) (pc : Nat) : Option CheckerEdge :=
  match ops[pc]? with
  | none => none
  | some op => some ((atSite jumps pc).map checkerJump |>.getD (defaultEdge pc op))

/-- Possible next PCs after a successful instruction in the interpreter's
    frame. A return/trap leaves the frame. An instruction can also trap before
    taking any of the listed successors. -/
def interpreterTargets (op : Op) (pc : Nat) (jump : Option Nat) : List Nat :=
  match op with
  | .if_ => (pc + 1) :: jump.toList
  | .else_ | .break _ | .continue _ => jump.toList
  | .end => [jump.getD (pc + 1)]
  | .stop => []
  | .loop | .plain => [pc + 1]

def interpreterJump (jumps : List (Jump ops)) (pc : Nat) : Option Nat :=
  (atSite jumps pc).map (fun j => j.target.anchor + 1)

def interpreterAt (jumps : List (Jump ops)) (pc : Nat) : List Nat :=
  match ops[pc]? with
  | none => []
  | some op => interpreterTargets op pc (interpreterJump jumps pc)

theorem interpreter_covered (jumps : List (Jump ops)) {pc dest : Nat}
    (takes : dest ∈ interpreterAt jumps pc) :
    ∃ edge, checkerAt jumps pc = some edge ∧ dest ∈ edge.targets pc := by
  cases row : ops[pc]? with
  | none => simp [interpreterAt, row] at takes
  | some op =>
    cases lookup : atSite jumps pc with
    | none =>
      refine ⟨defaultEdge pc op, by simp [checkerAt, row, lookup], ?_⟩
      cases op <;> simp_all [interpreterAt, interpreterJump, checkerAt, defaultEdge, interpreterTargets,
        CheckerEdge.targets]
    | some jump =>
      refine ⟨checkerJump jump, by simp [checkerAt, row, lookup], ?_⟩
      have correct := source_row jump.source
      rw [(atSite_found lookup).2, row] at correct
      cases jump with
      | mk source target =>
        cases source <;>
          simp_all [checkerJump, interpreterAt, interpreterJump, interpreterTargets, CheckerEdge.targets, sourceOp]

/-- Compare a candidate table with the interpreter's projected successors.
    Both tables use exactly one cell per instruction, including Stop. -/
def coversMap (ops : List Op) (jumps : List (Option Nat)) (candidate : List CheckerEdge) : Bool :=
  jumps.length == ops.length && candidate.length == ops.length &&
    (List.range ops.length).all (fun pc =>
      (interpreterTargets (ops[pc]?.getD .stop) pc (jumps[pc]?.getD none)).all
        (fun dest => ((candidate[pc]?.getD .stop).targets pc).contains dest))

theorem coversMap_sound {ops : List Op} {jumps : List (Option Nat)} {candidate : List CheckerEdge}
    (checked : coversMap ops jumps candidate = true) (row : ops[pc]? = some op)
    (takes : dest ∈ interpreterTargets op pc (jumps[pc]?.getD none)) :
    dest ∈ (candidate[pc]?.getD .stop).targets pc := by
  have all := (Bool.and_eq_true_iff.mp checked).2
  have inRange := List.mem_range.mpr (List.getElem?_eq_some_iff.mp row).1
  have covers := List.all_eq_true.mp all pc inRange
  simp only [row, Option.getD_some] at covers
  exact List.contains_iff_mem.mp (List.all_eq_true.mp covers dest takes)

theorem checker_target (jumps : List (Jump ops)) {pc dest : Nat} {edge : CheckerEdge}
    (lookup : checkerAt jumps pc = some edge) (takes : dest ∈ edge.targets pc) :
    dest = pc + 1 ∨ ∃ jump ∈ jumps, jump.source.pc = pc ∧ dest = jump.target.anchor + 1 := by
  cases row : ops[pc]? with
  | none => simp [checkerAt, row] at lookup
  | some op =>
    cases found : atSite jumps pc with
    | none =>
      left
      simp [checkerAt, row, found] at lookup
      subst edge
      cases op <;> simp_all [defaultEdge, CheckerEdge.targets]
    | some jump =>
      have matchSite := atSite_found found
      simp [checkerAt, row, found] at lookup
      subst edge
      cases jump with
      | mk source target =>
        cases source <;>
          simp only [checkerJump, CheckerEdge.targets, List.mem_cons, List.not_mem_nil,
            or_false] at takes
        all_goals first
          | exact Or.inr ⟨_, matchSite.1, matchSite.2, takes⟩
          | exact takes.imp_right (fun h => ⟨_, matchSite.1, matchSite.2, h⟩)

/-- PCs are relative to one function. The body length is an allowed destination
    value, with no instruction and therefore no outgoing interpreter edge. -/
theorem end_of_body (jumps : List (Jump ops)) :
    interpreterAt jumps ops.length = [] ∧ checkerAt jumps ops.length = none := by
  have outside : ops[ops.length]? = none := List.getElem?_eq_none (Nat.le_refl _)
  simp [interpreterAt, checkerAt, outside]

theorem vec_adjacency {rows : List VecFieldLoan.Row} {pc holder parent : Nat}
    (admit : VecFieldLoan.admits rows pc holder parent = true)
    (jumps : List (Jump (rows.map VecFieldLoan.Row.controlOp))) :
    (∃ dst value, rows[pc + 1]? = some (.intrinsic "vec_push" dst [holder, value])) ∧
    (∀ pred, pc + 1 ∈ interpreterAt jumps pred → pred = pc) := by
  refine ⟨VecFieldLoan.exact_receiver admit, ?_⟩
  have borrow : rows[pc]? = some (.fieldBorrow holder parent) :=
    of_decide_eq_true (Bool.and_eq_true_iff.mp admit).1
  intro pred arrives
  obtain ⟨edge, lookup, takes⟩ := interpreter_covered jumps arrives
  rcases checker_target jumps lookup takes with adjacent | ⟨jump, _, _, tagged⟩
  · exact (Nat.add_right_cancel adjacent).symm
  · have same : jump.target.anchor = pc := (Nat.add_right_cancel tagged).symm
    have delimiter := target_has_delimiter jump.target
    simp [same, List.getElem?_map, borrow, VecFieldLoan.Row.controlOp] at delimiter

end ControlMap
