import M1Frames

namespace M1

theorem map_success_iff {s : State} {f : Frame} (a : UInt64) (p : UInt8) (k : Slot)
    (live : s.phase = .live) (held : s.lease f = .held) :
    plan s (mapCall f a p) = some (install k f) ↔
      page a = some k ∧ s.owners.get k = none ∧ p = f.id := by
  cases ha : page a with
  | none => simp [mapCall, plan, ha, held, live, refuse, install]
  | some j =>
    simp [mapCall, ha, plan, held, live, install, refuse]
    split <;> simp_all
    rintro rfl
    exact ‹s.owners.get j = none ∧ p = f.id›.1

/-- Failure returns just two words at offsets 0 and 8. The trace rules out
even a temporary store to an owner or PTE followed by restoration. -/
theorem map_refusal {s : State} {f : Frame} (a : UInt64) (p : UInt8)
    (live : s.phase = .live) (held : s.lease f = .held)
    (bad : ∀ k, page a = some k → s.owners.get k ≠ none ∨ p ≠ f.id) :
    plan s (mapCall f a p) = some [.tag 1, .payload f] ∧
    step s (mapCall f a p) = some s := by
  have hr : plan s (mapCall f a p) = some (refuse f) := by
    cases ha : page a with
    | none => simp [mapCall, plan, ha, held, live]
    | some k =>
      rcases bad k ha with h | h <;> simp [mapCall, plan, ha, h, held, live]
  exact ⟨hr, by rw [step, hr]; rfl⟩

theorem occupied_refusal {s : State} {f old : Frame} {a : UInt64} {k : Slot}
    (live : s.phase = .live) (held : s.lease f = .held)
    (dest : page a = some k) (busy : s.owners.get k = some old) :
    plan s (mapCall f a f.id) = some [.tag 1, .payload f] ∧
    step s (mapCall f a f.id) = some s := by
  apply map_refusal a f.id live held
  intro j hj
  rw [dest, Option.some.injEq] at hj
  simp [← hj, busy]

theorem retirement_order {s : State} {a : UInt64} {k : Slot} {f : Frame}
    (live : s.phase = .live) (dest : page a = some k) (owner : s.owners.get k = some f) :
    plan s (.unmap (page a)) =
      some ((if f = .data then [Effect.scrub k] else []) ++
        [.pte k none, .invalidate k, .owner k none, .mark f .held, .tag 1, .payload f]) := by
  simp [plan, dest, live, owner, retire]

inductive ChildEvent where
  | exit (code : UInt64)
  | fault (code file line : UInt64)
  | trap (code file line : UInt64)
  | deadline
  deriving DecidableEq, Repr

/-- The veneer supplies an arbitrary event on positive-deadline entry.
An inner none is Unmapped. An outer none has no kernel continuation. -/
def run (s : State) (ticks : UInt16) (event : ChildEvent) : Option (State × Option ChildEvent) :=
  match plan s (.run (ticks == 0)) with
  | some [.enter] => some (commit s [.enter], some event)
  | some [.tag 3] => some (commit s [.tag 3], some .deadline)
  | some [.tag 4] => some (commit s [.tag 4], none)
  | _ => none

theorem run_preserves (s : State) (ticks : UInt16) (event : ChildEvent)
    (live : s.phase = .live) :
    run s ticks event = some (s,
      if s.owners = ⟨some .image, some .data⟩ then
        some (if ticks = 0 then .deadline else event)
      else none) := by
  by_cases layout : s.owners = ⟨some .image, some .data⟩ <;>
    by_cases zero : ticks = 0 <;> simp [run, plan, live, layout, zero, commit, applyEffect]

def swapped : State := {
  image := .mapped, data := .mapped
  owners := ⟨some .data, some .image⟩
  ptes := ⟨some .data, some .image⟩
}

theorem swapped_maps_but_cannot_run (ticks : UInt16) (event : ChildEvent) :
    execute (some {}) [.take, .take, mapCall .image 0x40001000 1, mapCall .data 0x40000000 2]
      = some swapped ∧ run swapped ticks event = some (swapped, none) := by
  exact ⟨by decide, by rw [run_preserves _ _ _ rfl]; rfl⟩

/-- After unmapping, the caller also owns any frames it already held. -/
def reclaim (s : State) : List Call :=
  [.unmap (some .code), .unmap (some .stack)] ++
  (if s.image = .free then [] else [.release .image]) ++
  (if s.data = .free then [] else [.release .data]) ++ [.close, .finish]

def done : State := { phase := .finished }

theorem reclaim_live (s : State) (h : s.valid) (live : s.phase = .live) :
    execute (some s) (reclaim s) = some done := by
  have all : states.all (fun u => u.phase != .live ||
      execute (some u) (reclaim u) == some done) = true := by decide +kernel
  have ok := List.all_eq_true.mp all s (mem_states _ h)
  simpa [live] using ok

/-- Fixture in platform/uefi/kernel.vva, including the two new takes after
child close. run_preserves quantifies over the child outcome. -/
def kernel : List Call := [
  .take, .take, .take, mapCall .image 0x40000000 3, mapCall .image 0xffff800000000000 1,
  mapCall .image 0x40000000 1, mapCall .data 0x40000000 2, mapCall .data 0x40001000 2,
  .run true, .run false, .unmap (page 0x40000000), .release .image,
  .unmap (page 0x40001000), .release .data, .run false, .close,
  .take, .take, .release .image, .release .data, .finish]

theorem kernel_reclaims : execute (some {}) kernel = some done := by decide

theorem finish_requires_retirement (s : State) :
    step s .finish = some done → s.valid → s = {phase := .closed} := by
  simp only [step, plan]
  split
  · rename_i h
    intro _ hv
    simp only [State.valid, Bool.and_eq_true, beq_iff_eq] at hv
    have empty : s.owners = {} := by simpa [h.1] using hv.1.2
    have clean := hv.1.1.2.trans empty
    cases s
    simp_all
  · simp

end M1
