import InstructionCoverage

/-!
Graph actions for the bounded velvalia IR reader. The full list at an
instruction ordinal matters. An empty promise still counts as an action.
Match resolved keys, allowing different references to the same target.
The typed projections separately check the argument, place and cleanup
shape. Only the cases admitted by Coverage.parseLine are supported here.
-/
namespace Vva.UnitEffects.Sites
open Coverage

def atOrdinal (sites : List Site) (j : Nat) := sites.filter (fun s => s.ordinal == j)

/-- Exactly the actions at a single instruction, including silent ones. -/
def At (pin : UnitKey) (types : List String) (b : Block String) (g : Graph)
    (j : Nat) (op : Op) (actions : List Site) : Prop :=
  match op with
  | .silent _ | .unit _ | .ret _ => actions = []
  | .call _ _ _ name =>
    ∃ ref, actions = [⟨j, .call ref⟩] ∧ g.resolve ref = some ⟨pin, name, .function⟩
  | .drop conditional root path =>
    ∃ ref k, actions = [⟨j, if conditional then .dropIf ref else .drop ref⟩] ∧
      dropIndex types b.locals root path = some k ∧
      g.resolve ref = some ⟨pin, "t" ++ toString k, .cleanup⟩

private def fits (pin : UnitKey) (types : List String) (b : Block String) (g : Graph)
    (j : Nat) : Op → List Site → Bool
  | .silent _, [] | .unit _, [] | .ret _, [] => true
  | .call _ _ _ name, [⟨i, .call ref⟩] =>
    decide (i = j ∧ g.resolve ref = some ⟨pin, name, .function⟩)
  | .drop false root path, [⟨i, .drop ref⟩]
  | .drop true root path, [⟨i, .dropIf ref⟩] =>
    (dropIndex types b.locals root path).any fun k =>
      decide (i = j ∧ g.resolve ref = some ⟨pin, "t" ++ toString k, .cleanup⟩)
  | _, _ => false

-- Check the entire graph list for orphans as well as visiting every
-- physical instruction. A failed decode cannot certify a silent ordinal.
def check (pin : UnitKey) (types names : List String) (b : Block String) (g : Graph)
    (sites : List Site) : Bool :=
  sites.all (fun s => s.ordinal < b.code.length) &&
    b.code.zipIdx.all fun (line, j) =>
      (parseLine names line).any fun p => fits pin types b g j p.2 (atOrdinal sites j)

variable {pin : UnitKey} {types names : List String} {b : Block String} {g : Graph}
  {sites : List Site} {j : Nat} {op : Op}

private theorem fits_sound (h : fits pin types b g j op sites = true) :
    At pin types b g j op sites := by
  unfold fits at h
  split at h
  · rfl
  · rfl
  · rfl
  · obtain ⟨rfl, target⟩ := of_decide_eq_true h
    exact ⟨_, rfl, target⟩
  all_goals try contradiction
  all_goals
    obtain ⟨k, slot, ok⟩ := any_some h
    obtain ⟨rfl, target⟩ := of_decide_eq_true ok
    exact ⟨_, k, rfl, slot, target⟩

/-- Every instruction has exactly its specified actions. Every site belongs
to one of these groups, even if its action has no observable effect. -/
theorem correspondence (h : check pin types names b g sites = true) :
    (∀ i line, b.code[i]? = some line → ∃ loc op, parseLine names line = some (loc, op) ∧
      At pin types b g i op (atOrdinal sites i)) ∧
    ∀ s ∈ sites, s ∈ atOrdinal sites s.ordinal ∧ ∃ line, b.code[s.ordinal]? = some line := by
  obtain ⟨bounds, rows⟩ := Bool.and_eq_true_iff.mp h
  constructor
  · intro i line slot
    obtain ⟨⟨loc, ins⟩, parsed, ok⟩ :=
      any_some (List.all_eq_true.mp rows (line, i) (List.mk_mem_zipIdx_iff_getElem?.mpr slot))
    exact ⟨loc, ins, parsed, fits_sound ok⟩
  · intro s member
    have bound : s.ordinal < b.code.length := of_decide_eq_true (List.all_eq_true.mp bounds s member)
    exact ⟨List.mem_filter.mpr ⟨member, by simp⟩, _, List.getElem?_eq_getElem bound⟩

end Vva.UnitEffects.Sites
