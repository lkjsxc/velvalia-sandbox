import IRStep

/-! Row-level regression independent of the source fixtures. The companion
    generated parser audit checks the operand roles against the pinned D3
    parser. These examples check actual transfer effects and edge targets. -/
namespace Vva.IRStepAudit
open IRStep

def ds : List Decl :=
  [⟨0,.unit,true⟩,⟨1,.flag,true⟩,⟨1,.flag,true⟩,
   ⟨3,.i64,true⟩,⟨3,.i64,true⟩,⟨3,.i64,true⟩,
   ⟨4,.usize,true⟩,⟨4,.usize,true⟩,⟨4,.usize,true⟩,
   ⟨7,.slice,true⟩,⟨8,.item,true⟩,⟨9,.vec,true⟩,
   ⟨10,.sharedVec,true⟩,⟨11,.mutVec,true⟩,⟨12,.sharedItem,true⟩,
   ⟨9,.vec,true⟩]

def graph : List (List String) :=
  [["loop"],["if","1"],["continue"],["else"],["break"],["end"],["end"],["return","3"]]

theorem edge_targets : decodeRows ds graph =
    some [.jump .normal 1,.branch 1 2 4,.jump .back 1,.jump .normal 6,
      .jump .leave 7,.jump .normal 6,.jump .back 1,.ret 3] := by decide

-- Malformed structure and unknown unreachable rows are never silently skipped.
example : decodeRows ds [["loop"],["return","3"]] = none := by decide
example : decodeRows ds [["if","1"],["else"],["else"],["end"],["return","3"]] = none := by decide
example : decodeRows ds [["break"],["return","3"]] = none := by decide
example : decodeRows ds [["if","1"],["return","3"],["end"]] = none := by decide
example : decodeRows ds [["return","3"],["continue-to","0"]] = none := by decide
example : decodeRows ds [["return","3"],["trap","bad"]] = none := by decide

def prog (row : IRStep.Instr) : Program := ⟨.vector,ds,[row,.ret 3]⟩

def one (o : Op) (s : State) : Option (List Transition) :=
  successors (prog (.op o)) 0 s

def empty : IRStep.Slots := List.replicate ds.length none
def withSlots (bs : List (Nat × Value)) (xs : Option (List Nat) := none) : State :=
  ⟨bs.foldl (fun acc (i,v) => acc.set i (some v)) empty,xs,xs.isSome⟩

def n (x : Nat) (tag : Stamp := .plain) : Value := .num (.exact x) tag

def edge (s : State) (bs : List (Nat × Option Value)) (delta : Delta := .keep)
    (kind : EdgeKind := .normal) (target : Nat := 1) : Transition :=
  ⟨kind,target,bs.foldl (fun acc (i,v) => acc.set i v) s.slots,delta⟩

example : one (.literal 3 8) (withSlots []) =
  some [edge (withSlots []) [(3,some (n 8))]] := by decide

example : one (.unit 0) (withSlots []) =
  some [edge (withSlots []) [(0,some .unit)]] := by decide

example : one (.copy 3 4) (withSlots [(4,n 8)]) =
  some [edge (withSlots [(4,n 8)]) [(3,some (n 8))]] := by decide

example : one (.copy 3 4) (withSlots [(3,n 9),(4,n 8)]) = none := by decide

def scalar := withSlots [(3,n 9),(4,n 8),(5,n 2)]

example : one (.move 3 4 true) scalar =
  some [edge scalar [(4,none),(3,some (n 8))]] := by decide
example : one (.move 3 4 false) scalar = none := by decide
example : one (.drop 3) scalar = some [edge scalar [(3,none)]] := by decide
example : one (.arith 4 4 5 .mul) scalar =
  some [edge scalar [(4,none),(5,none),(4,some (n 16))]] := by decide
example : one (.arith 4 4 4 .add) scalar = none := by decide
example : one (.cmp 1 4 5 .lt) scalar =
  some [edge scalar [(4,none),(5,none),(1,some (.flag false))]] := by decide
example : one (.not 2 1) (withSlots [(1,.flag false)]) =
  some [edge (withSlots [(1,.flag false)]) [(1,none),(2,some (.flag true))]] := by decide

def owned := withSlots [(11,.vector),(6,n 0)] (some [0,1,2,3])
def shared := withSlots [(11,.vector),(12,.loan 11 false none 4)] (some [0,1,2,3])
def exclusive := withSlots [(11,.vector),(13,.loan 11 true none 4),(10,.item 4),
  (7,n 0 (.seen 11 4))] (some [0,1,2,3])

example : one (.newVec 11) (withSlots []) =
  some [edge (withSlots []) [(11,some .vector)] .new] := by decide
example : one (.newVec 15) owned = none := by decide
example : one (.item 10 3) (withSlots [(3,n 4)]) =
  some [edge (withSlots [(3,n 4)]) [(3,none),(10,some (.item 4))]] := by decide
example : one (.borrow 12 11 false none) owned =
  some [edge owned [(12,some (.loan 11 false none 4))]] := by decide
example : one (.borrow 14 11 false (some 6)) owned =
  some [edge owned [(14,some (.loan 11 false (some 0) 4))]] := by decide
example : one (.borrow 13 11 true none) shared = none := by decide
example : one (.drop 11) shared = none := by decide
example : one (.move 15 11 true) shared = none := by decide

theorem fresh_len : one (.len 6 12) shared =
  some [edge shared [(12,none),(6,some (n 4 (.seen 11 4)))]] := by decide

example : one (.push 0 13 10) exclusive =
  some [edge exclusive [(13,none),(10,none),(0,some .unit)] (.append 4),
    edge exclusive [] (.failedPush 4) .trap 2] := by decide

def afterPush := (edge exclusive [(13,none),(10,none),(0,some .unit)] (.append 4)).apply exclusive

-- The scalar is still present, but cannot license a read using old extent.
example : afterPush.get 7 = some (n 0 (.seen 11 4)) := by decide
theorem retained_refused : vectorIndex afterPush 11 7 = false := by decide
example : one (.readVec 3 11 7) afterPush =
  some [edge afterPush [(3,some (n 0))]] := by decide

-- A moving assignment invalidates provenance even if the owner later returns.
def stamped := withSlots [(11,.vector),(6,n 0 (.seen 11 4))] (some [0,1,2,3])
example : one (.move 15 11 true) stamped =
  some [edge stamped [(11,none),(15,some .vector),(6,some (n 0 .conflict))]] := by decide
example : one (.readVec 3 11 6) owned =
  some [edge owned [(3,some (n 0))]] := by decide

def elementLoan := withSlots [(11,.vector),(14,.loan 11 false (some 2) 4)] (some [0,1,2,3])
example : one (.readLoan 3 14) elementLoan =
  some [edge elementLoan [(3,some (n 2))]] := by decide
example : one (.drop 14) elementLoan = some [edge elementLoan [(14,none)]] := by decide

def slice := withSlots [(9,.slice .equal),(6,.num (.rank .below) .plain)]
example : successors ⟨.point,ds,[.op (.readSlice 3 9 6),.ret 3]⟩ 0 slice =
  some [edge slice [(3,some (.num .opaque .plain))]] := by decide
example : sliceIndex slice 9 6 = true := by decide

def cond := withSlots [(1,.flag true)]
example : successors (prog (.branch 1 1 1)) 0 cond =
  some [edge cond [(1,none)] .keep .yes] := by decide
example : successors (prog (.jump .back 0)) 0 cond =
  some [edge cond [] .keep .back 0] := by decide
example : successors (prog (.ret 3)) 0 (withSlots [(3,n 1)]) =
  some [edge (withSlots [(3,n 1)]) [(3,none)] .keep .returned 4] := by decide
example : successors (prog (.ret 3)) 2 cond = some [] := by decide

#print axioms edge_targets
#print axioms fresh_len
#print axioms retained_refused
end Vva.IRStepAudit
