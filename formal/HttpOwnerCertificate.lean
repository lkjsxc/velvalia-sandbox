namespace Vva.HttpRejection.OwnerCertificate

abbrev Table (S : Type) := Array (Option S)
abbrev Flow (S : Type) := Nat → S → Option (S × List Nat)

def checked [BEq S] (table : Table S) (limit : Nat) (initial : S) (step : Flow S) : Bool :=
  table[0]?.join == some initial && (List.range limit).all fun pc =>
    match table[pc]?.join with
    | none => true
    | some s =>
      match step pc s with
      | none => false
      | some (out,dests) => dests.all fun d => d ≤ limit && table[d]?.join == some out

/-- A finite sequence of successful instruction transfers. Both successors
    of a conditional are available. The terminal cut has no outgoing step. -/
inductive Reaches (limit : Nat) (initial : S) (step : Flow S) : Nat → S → Prop
  | start : Reaches limit initial step 0 initial
  | next {pc state out dests d} (before : Reaches limit initial step pc state)
      (inside : pc < limit) (transfer : step pc state = some (out,dests)) (edge : d ∈ dests) :
      Reaches limit initial step d out

theorem recorded [BEq S] [LawfulBEq S] {table : Table S} {limit : Nat} {initial : S} {step : Flow S}
    (valid : checked table limit initial step = true) (path : Reaches limit initial step pc state) :
    table[pc]?.join = some state := by
  obtain ⟨entry,all⟩ := Bool.and_eq_true_iff.mp valid
  induction path with
  | start => exact beq_iff_eq.mp entry
  | next _ inside transfer edge ih =>
    have row := List.all_eq_true.mp all _ (List.mem_range.mpr inside)
    simp only [ih,transfer] at row
    exact beq_iff_eq.mp (Bool.and_eq_true_iff.mp (List.all_eq_true.mp row _ edge)).2

#print axioms recorded

end Vva.HttpRejection.OwnerCertificate
