import MovingVecPerm

namespace MovingVec.Controls
open MovingVec

def empty : Mem := ⟨0, []⟩
theorem empty_fresh : Fresh empty := by intro p _; rfl

def withFrame (b : Block) : Mem := (empty.alloc b).alloc ⟨16, [99]⟩
theorem withFrame_fresh (b : Block) : Fresh (withFrame b) :=
  fresh_alloc _ (fresh_alloc empty empty_fresh b) _

def base : Mem := withFrame ⟨16, [20, 22]⟩
def start : State :=
  ⟨base, ⟨some 0, [20, 22], [30, 40, 50], [], none, 0⟩⟩
theorem start_valid : Valid start := by
  refine ⟨⟨withFrame_fresh _, ⟨⟨16, [20, 22]⟩, by decide, rfl, by unfold Block.sized; decide⟩⟩, by decide, ?_⟩
  intro l h; contradiction

def accepted (v : Variant) (m : Mem) (xs : List Elem) (bytes : Nat) : Bool :=
  observe m xs bytes (reallocate v m (some 0) bytes .move)

def returnView : Option Outcome → Option (Addr × Block × Option Block × Option Block)
  | some (.returned m p) => do
    let b ← m.get p
    pure (p, b, m.get 0, m.get 1)
  | _ => none

-- Actual first non-null growth of the P7 Vec<i64>: four 8-byte elements,
-- native descriptor capacity 4 -> 8, allocator payload 32 -> 64 bytes.
def p7 : Mem := withFrame ⟨32, [1, 2, 3, 4]⟩
theorem p7_input : Input p7 (some 0) [1, 2, 3, 4] :=
  ⟨withFrame_fresh _, ⟨⟨32, [1, 2, 3, 4]⟩, by decide, rfl, by unfold Block.sized; decide⟩⟩

def goodAccepted : Bool := accepted .good p7 [1, 2, 3, 4] 64
def p7Accepted : Bool := accepted .tooSmall p7 [1, 2, 3, 4] 64
def transposeAccepted : Bool := accepted .transpose base [20, 22] 32
example : goodAccepted = true := by decide
example : p7Accepted = false := by decide
example : transposeAccepted = false := by decide
example : returnView (reallocate .good p7 (some 0) 64 .move) =
    some (2, ⟨64, [1, 2, 3, 4]⟩, none, some ⟨16, [99]⟩) := by decide
example : returnView (reallocate .tooSmall p7 (some 0) 64 .move) =
    some (0, ⟨32, [1, 2, 3, 4]⟩, some ⟨32, [1, 2, 3, 4]⟩, some ⟨16, [99]⟩) := by decide
example : rawAppend p7 0 4 5 = none := by decide

-- Pro's two-element transposition is memory-safe at this abstraction,
-- satisfies length and multiset, and nevertheless fails the ordered law.
example : returnView (reallocate .transpose base (some 0) 32 .move) =
    some (2, ⟨32, [22, 20]⟩, none, some ⟨16, [99]⟩) := by decide
example : ([22, 20] : List Elem).length = [20, 22].length := by decide
example : ([22, 20] : List Elem).Perm [20, 22] := List.Perm.swap 20 22 []
example : accepted .transpose base [20, 22] 32 = false := by decide

/-- Neither mutant has a proof of the SAME universal contract, not merely
    a failing sample asserted without a link to the contract. -/
def Universal (v : Variant) : Prop :=
  ∀ m ptr xs, Input m ptr xs → ∀ bytes choice,
    ∃ out, reallocate v m ptr bytes choice = some out ∧ Contract m ptr xs bytes out

theorem good_universal : Universal .good := by
  intro m ptr xs hi bytes choice
  exact good_reallocate hi bytes choice

theorem p7_rejected : ¬ Universal .tooSmall := by
  intro h
  obtain ⟨out, hrun, hc⟩ := h p7 (some 0) [1, 2, 3, 4] p7_input 64 .move
  have hobs := contract_observed hc
  rw [← hrun] at hobs
  exact (by decide : p7Accepted ≠ true) hobs

theorem transpose_rejected : ¬ Universal .transpose := by
  intro h
  obtain ⟨out, hrun, hc⟩ := h base (some 0) [20, 22] start_valid.backing 32 .move
  have hobs := contract_observed hc
  rw [← hrun] at hobs
  exact (by decide : transposeAccepted ≠ true) hobs

-- Size-class boundaries and every real reallocate branch.
example : payloadCapacity 0 = some 16 := by decide
example : payloadCapacity 16 = some 16 := by decide
example : payloadCapacity 17 = some 32 := by decide
example : payloadCapacity 9223372036854775808 = some 9223372036854775808 := by decide
example : payloadCapacity 9223372036854775809 = none := by decide
example : reallocate .good empty none 24 .move = some (.returned (empty.alloc ⟨32, []⟩) 0) := by decide
example : reallocate .good empty none 24 .refuse = some (.refused empty) := by decide
example : reallocate .good base (some 0) 8 .refuse = some (.returned base 0) := by decide
example : reallocate .good base (some 0) 32 .refuse = some (.refused base) := by decide
example : reallocate .good base (some 0) 9223372036854775809 .move = some (.refused base) := by decide

def large : Mem := withFrame ⟨2097152, [20, 22]⟩
example : returnView (reallocate .good large (some 0) 2097153 .inPlace) =
    some (0, ⟨4194304, [20, 22]⟩, some ⟨4194304, [20, 22]⟩, some ⟨16, [99]⟩) := by decide
example : returnView (reallocate .good large (some 0) 2097153 .move) =
    some (2, ⟨4194304, [20, 22]⟩, none, some ⟨16, [99]⟩) := by decide
example : reallocate .good large (some 0) 2097153 .refuse = some (.refused large) := by decide

-- Copy-before-retire: a raw read of the staging copy succeeds, but no
-- vector permission exists for it. There is no duplicate element owner.
def staged : Mem := (base.alloc ⟨32, []⟩).put 2 (some ⟨32, [20, 22]⟩)
example : rawCopy .good (base.alloc ⟨32, []⟩) 0 2 16 = some staged := by decide
example : rawRead staged 0 0 = some 20 := by decide
example : rawRead staged 2 0 = some 20 := by decide
example : ¬ Allowed start.ghost (.read 2 0) := by decide
example : ¬ Allowed start.ghost (.destroy 2) := by decide

def useAfterFree : Bool := (run start [.destroy 0, .read 0 0]).isSome
def doubleFree : Bool := (run start [.destroy 0, .destroy 0]).isSome
example : useAfterFree = false := by decide
example : doubleFree = false := by decide
example : (rawFree base 0 >>= fun m => rawRead m 0 0) = none := by decide
example : (rawFree base 0 >>= fun m => rawFree m 0) = none := by decide

def lease0 : Loan := ⟨0, 0, 1⟩
def lease1 : Loan := ⟨1, 0, 1⟩
def loanAcrossGrow : Bool := (run start [.borrow 0 1, .reserve 0 32 .move]).isSome
example : loanAcrossGrow = false := by decide
example : (run start [.borrow 0 1, .reserve 0 32 .refuse]).isNone = true := by decide
example : (run start [.borrow 0 1, .reserve 0 8 .move]).isNone = true := by decide
example : (run start [.borrow 0 1, .push 0 .move true]).isNone = true := by decide
example : (run start [.borrow 0 1, .destroy 0]).isNone = true := by decide
example : (run start [.borrow 0 1, .endLoan lease0, .reserve 0 32 .move, .readLoan lease0]).isNone = true := by decide
example : (run start [.borrow 0 1, .endLoan lease0, .borrow 0 1, .readLoan lease0]).isNone = true := by decide
example : (run start [.borrow 0 1, .endLoan lease0, .borrow 0 1, .readLoan lease1]).isSome = true := by decide
example : (run start [.reserve 0 32 .move, .read 0 0]).isNone = true := by decide
example : (run start [.read 0 2]).isNone = true := by decide
example : (run start [.read 1 0]).isNone = true := by decide
example : rawRead base 1 0 = some 99 := by decide

structure Snapshot where
  owner : Option Addr
  capacity : Option Nat
  cells : List Elem
  pending : List Elem
  dropped : List Elem
  oldBlock : Option Block
  unrelatedBlock : Option Block
  events : List Event
  deriving DecidableEq, Repr

def snapshot (r : Option (State × List Event)) : Option Snapshot := do
  let (s, ev) ← r
  let cap := (s.ghost.owner.bind s.raw.get).map Block.capacity
  pure ⟨s.ghost.owner, cap, s.ghost.cells, s.ghost.pending, s.ghost.dropped,
    s.raw.get 0, s.raw.get 1, ev⟩

-- Failure before relocation: no backing changed, only the transferred
-- input 30 was destroyed. Subsequent failure is a separate allocation.
example : snapshot (run start [.push 0 .refuse true]) =
    some ⟨some 0, some 16, [20, 22], [40, 50], [30],
      some ⟨16, [20, 22]⟩, some ⟨16, [99]⟩, [.failedBeforeMove 30]⟩ := by decide

-- Failure after a real move: old incarnation dead, new still owns the
-- exact prefix, and only input 30 was destroyed. No rollback or old drop.
example : snapshot (run start [.push 0 .move false]) =
    some ⟨some 2, some 32, [20, 22], [40, 50], [30],
      none, some ⟨16, [99]⟩, [.failedAfterReserve 30]⟩ := by decide
example : (run start [.push 0 .move false, .read 0 0]).isNone = true := by decide

-- Release the loan, grow, append, pop and drop in explicit temporal order.
example : snapshot (run start [.borrow 0 1, .readLoan lease0, .endLoan lease0,
    .push 0 .move true, .push 2 .move true, .popDrop 2, .destroy 2]) =
    some ⟨none, none, [], [50], [40, 20, 22, 30], none, some ⟨16, [99]⟩,
      [.borrowed lease0, .read 22, .ended lease0, .pushed 30, .pushed 40,
       .poppedAndDropped 40, .destroyed [20, 22, 30]]⟩ := by decide

-- Both failures are recoverable only in this hypothetical wrapper. Check
-- exact cleanup and continuation, including an old-slot read through the
-- NEW backing and an appended input that is later popped and dropped.
example : snapshot (run start [.push 0 .refuse true, .push 0 .move false,
    .read 2 1, .push 2 .move true, .popDrop 2, .destroy 2]) =
    some ⟨none, none, [], [], [30, 40, 50, 20, 22], none, some ⟨16, [99]⟩,
      [.failedBeforeMove 30, .failedAfterReserve 40, .read 22,
       .pushed 50, .poppedAndDropped 50, .destroyed [20, 22]]⟩ := by decide

end MovingVec.Controls

#print axioms MovingVec.payload_class_exact
#print axioms MovingVec.good_success
#print axioms MovingVec.good_reallocate
#print axioms MovingVec.pooled_copy_stage
#print axioms MovingVec.staging_not_owned
#print axioms MovingVec.reserve_sound
#print axioms MovingVec.push_safe
#print axioms MovingVec.pop_safe
#print axioms MovingVec.destroy_safe
#print axioms MovingVec.permission_step
#print axioms MovingVec.trace_preserves
#print axioms MovingVec.run_preserves
#print axioms MovingVec.Controls.good_universal
#print axioms MovingVec.Controls.p7_rejected
#print axioms MovingVec.Controls.transpose_rejected
