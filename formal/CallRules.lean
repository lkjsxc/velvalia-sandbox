import CallInput

namespace Vva.Calls

/-! An unfuelled big-step specification. A call derivation contains a fresh
    callee derivation and the continuation on the suspended caller. -/
mutual
  inductive Returns (fs : List Function) : Nat → List Word → Word → Prop where
    | frame {id args fn value} :
        fs[id]? = some fn → args.length = fn.arity → fn.arity ≤ fn.size →
        Steps fs fn.result (fresh fn.size args) fn.code value → Returns fs id args value

  inductive Steps (fs : List Function) : {n : Nat} → Fin n → Slots n Word → List (Stmt n) → Word → Prop where
    | ret {n} {r : Fin n} {s v} :
        cleanReturn s r = true → s r = some v → Steps fs r s [] v
    | scalar {n} {r : Fin n} {s t inst rest v} :
        step id Bin.eval s inst = some t → Steps fs r t rest v →
        Steps fs r s (.scalar inst :: rest) v
    | call {n} {r : Fin n} {s d g args values retained value resumed rest v} :
        takeArgs s args = some (values, retained) → Returns fs g values value →
        put retained d value = some resumed → Steps fs r resumed rest v →
        Steps fs r s (.call d g args :: rest) v
end

private theorem code_sound (fs : List Function) (invoke : Nat → List Word → Option Word)
    (sound : ∀ g xs w, invoke g xs = some w → Returns fs g xs w)
    (r : Fin n) (s : Slots n Word) (code : List (Stmt n)) (w : Word)
    (ok : runCode id Bin.eval invoke r s code = some w) : Steps fs r s code w := by
  induction code generalizing s with
  | nil =>
    simp only [runCode, runCodeWith, total, finish] at ok
    split at ok
    next h => exact .ret h ok
    next => contradiction
  | cons i is ih =>
    cases i with
    | scalar inst =>
      cases ht : step id Bin.eval s inst with
      | none => simp [runCode, runCodeWith, total, ht] at ok
      | some t => exact .scalar ht (ih t (by simpa [runCode, runCodeWith, total, ht] using ok))
    | checked site d op a b =>
      cases ht : takeChecked id s a b with
      | none => simp [runCode, runCodeWith, total, ht] at ok
      | some p =>
        obtain ⟨⟨x,y⟩, rest⟩ := p
        simp [runCode, runCodeWith, total, ht] at ok
    | call d g args =>
      cases ha : takeArgs s args with
      | none => simp [runCode, runCodeWith, total, ha] at ok
      | some p =>
        obtain ⟨xs, retained⟩ := p
        cases hv : invoke g xs with
        | none => simp [runCode, runCodeWith, total, ha, hv] at ok
        | some v =>
          cases ht : put retained d v with
          | none => simp [runCode, runCodeWith, total, ha, hv, ht] at ok
          | some t => exact .call ha (sound g xs v hv) ht (ih t (by simpa [runCode, runCodeWith, total, ha, hv, ht] using ok))

theorem derives_return (fs : List Function) (depth idx : Nat) (xs : List Word) (w : Word)
    (ok : run id Bin.eval fs depth idx xs = some w) : Returns fs idx xs w := by
  induction depth generalizing idx xs w with
  | zero => simp [run, runWith] at ok
  | succ k ih =>
    cases hl : fs[idx]? with
    | none => simp [run, runWith, hl] at ok
    | some fn =>
      by_cases h : xs.length = fn.arity ∧ fn.arity ≤ fn.size
      · obtain ⟨len, bound⟩ := h
        exact .frame hl len bound (code_sound fs _ ih _ _ _ _ (by simpa [run, runWith, hl, len, bound, guard] using ok))
      · simp [run, runWith, hl, guard, h, failure] at ok

/-- Conversely, any derivation whose call graph fits the structural depth
    is reproduced by evaluation. Scalar steps do not consume call depth. -/
private theorem code_complete (fs : List Function) (invoke : Nat → List Word → Option Word)
    (okTarget : Nat → Bool) (complete : ∀ g xs w, okTarget g = true → Returns fs g xs w → invoke g xs = some w)
    (r : Fin n) (s : Slots n Word) (code : List (Stmt n)) (v : Word)
    (edges : code.all (fun | .scalar _ | .checked .. => true | .call _ g _ => okTarget g) = true)
    (proof : Steps fs r s code v) : runCode id Bin.eval invoke r s code = some v := by
  induction code generalizing s with
  | nil =>
    cases proof with
    | ret h hv => simp [runCode, runCodeWith, total, finish, h, hv]
  | cons i is ih =>
    simp only [List.all_cons, Bool.and_eq_true] at edges
    obtain ⟨head, rest⟩ := edges
    cases proof with
    | scalar h tail =>
      simp [runCode, runCodeWith, total, h]
      exact ih _ rest tail
    | call ha sub hp tail =>
      simp [runCode, runCodeWith, total, ha, complete _ _ _ head sub, hp]
      exact ih _ rest tail

theorem reproduces_return (fs : List Function) (depth idx : Nat) (xs : List Word) (w : Word)
    (edges : reachable fs depth idx = true) (proof : Returns fs idx xs w) :
    run id Bin.eval fs depth idx xs = some w := by
  induction depth generalizing idx xs w with
  | zero => simp [reachable] at edges
  | succ k ih =>
    cases proof with
    | frame hl len bound body =>
      simp only [reachable, hl] at edges
      simp [run, runWith, hl, len, bound, guard]
      refine code_complete fs _ (reachable fs k) ih _ _ _ _ ?_ body
      refine Eq.trans ?_ edges
      congr 1
      funext op
      cases op <;> rfl

private theorem covered_target (lines : List String) (idx : Nat) (xs : List Expr) (expected : Expr)
    (cert : certifies lines idx xs expected = true) (fs : List Function) (hp : parseProgram lines = some fs) :
    reachable fs fs.length idx = true := by
  have hg : closedGraph fs = true := by
    cases h : parseFunctions lines with
    | none => simp [parseProgram, h] at hp
    | some parsed =>
      by_cases accept : closedGraph parsed = true
      · simp [parseProgram, h, accept] at hp
        exact hp ▸ accept
      · simp [parseProgram, h, accept] at hp
  have value : run Expr.lit Expr.bin fs fs.length idx xs = some expected := by
    simpa [certifies, hp] using cert
  have lt : idx < fs.length := by
    by_cases h : idx < fs.length
    · exact h
    · have absent : fs[idx]? = none := List.getElem?_eq_none (Nat.le_of_not_gt h)
      cases hd : fs.length with
      | zero => simp [hd, run, runWith] at value
      | succ k => simp [hd, run, runWith, absent] at value
  exact List.all_eq_true.mp hg idx (List.mem_range.mpr lt)


/-- The certified value is the unique result permitted by the unfuelled rules. -/
theorem certified_return (lines : List String) (idx : Nat) (xs : List Expr) (expected : Expr)
    (cert : certifies lines idx xs expected = true) :
    ∃ fs, parseProgram lines = some fs ∧ ∀ ρ w,
      Returns fs idx (xs.map (Expr.eval ρ)) w ↔ w = expected.eval ρ := by
  obtain ⟨fs, hp, hv⟩ := file_result _ _ _ _ cert
  refine ⟨fs, hp, fun ρ w => ⟨?_, ?_⟩⟩
  · intro proof
    have hx := reproduces_return _ _ _ _ _ (covered_target _ _ _ _ cert fs hp) proof
    rw [hv ρ] at hx
    exact (Option.some.inj hx).symm
  · rintro rfl
    exact derives_return _ _ _ _ _ (hv ρ)

/-- On an admitted checked certificate, the strict execution returns exactly
    the expression result, including the located trap outcome. Structural refusal
    is impossible; a failed checked operation stops before destination write. -/
theorem certified_located_result (lines : List String) (idx : Nat) (xs : List Expr)
    (expected : CheckedExpr) (cert : certifiesChecked lines idx xs expected = true) :
    ∃ fs, parseProgram lines = some fs ∧ ∀ ρ : Nat → Word,
      runStrict fs fs.length idx (xs.map (Expr.eval ρ)) =
        some (expected.eval (fun i => .ok (ρ i))) := by
  obtain ⟨fs, hp, eval⟩ := file_located_result _ _ _ _ cert
  refine ⟨fs, hp, fun ρ => strict_result_agreement _ _ _ _ _ ?_⟩
  simpa [List.map_map, Function.comp_def] using eval ρ

/-- Erasing only the trap label recovers the previous checked result contract. -/
theorem certified_checked_result (lines : List String) (idx : Nat) (xs : List Expr)
    (expected : CheckedExpr) (cert : certifiesChecked lines idx xs expected = true) :
    ∃ fs, parseProgram lines = some fs ∧ ∀ ρ : Nat → Word,
      (runStrict fs fs.length idx (xs.map (Expr.eval ρ))).map Except.toOption =
        some ((expected.eval (fun i => .ok (ρ i))).toOption) := by
  obtain ⟨fs, hp, result⟩ := certified_located_result lines idx xs expected cert
  exact ⟨fs, hp, fun ρ => by rw [result ρ]; rfl⟩

#print axioms certified_located_result
#print axioms certified_checked_result
#print axioms certified_return
end Vva.Calls
