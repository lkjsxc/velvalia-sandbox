import M1Contract

namespace M1

private def liveStates := states.filter (·.phase == .live)

/-- Construct each requested partition from the provider's first-free order. -/
private def arrange (s : State) (f : Frame) : List Call :=
  if s.owners.code = some f then [mapCall f 0x40000000 f.id]
  else if s.owners.stack = some f then [mapCall f 0x40001000 f.id]
  else if s.lease f = .free then [.release f]
  else []

def reach (s : State) := [.take, .take] ++ arrange s .image ++ arrange s .data

theorem reachable_live (s : State) (h : s.valid) (live : s.phase = .live) :
    execute (some {}) (reach s) = some s := by
  have all : liveStates.all (fun u => execute (some {}) (reach u) == some u) = true :=
    by decide +kernel
  exact eq_of_beq (List.all_eq_true.mp all s (List.mem_filter.mpr ⟨mem_states _ h, by simp [live]⟩))

private def heldInputs := liveStates.flatMap fun s =>
  [Frame.image, .data].filterMap fun f =>
    if s.lease f = .held then some (s, f) else none

/-- The third representative stands for every address with page a = none.
The two tests below distinguish refusal from a missing or malformed reply. -/
private def decisions := heldInputs.flatMap fun (s,f) =>
  [0x40000000, 0x40001000, 0].flatMap fun a =>
    (List.range 256).map fun n =>
      let t := plan s (mapCall f a n.toUInt8)
      let accepted := (page a).any fun k => t == some (install k f)
      let refused := t == some (refuse f)
      let occupied := (page a).any fun k => (s.owners.get k).isSome
      (accepted, refused, refused && occupied && n.toUInt8 == f.id)

set_option maxRecDepth 16384 in
set_option maxHeartbeats 4000000 in
theorem map_census :
    liveStates.length = 14 ∧ liveStates.Nodup ∧ heldInputs.length = 8 ∧
    decisions.length = 6144 ∧ decisions.countP (·.1) = 12 ∧
    decisions.countP (·.2.1) = 6132 ∧ decisions.countP (·.2.2) = 4 := by
  decide +kernel

end M1
