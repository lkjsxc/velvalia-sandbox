import LendingInput

/-! Only the exact transfer of an *already held* exclusive input. Parent
    reborrowing, writes and establishing the initial set of live loans are
    outside this rule. Caller slots and supplied external loans are inspected. -/
namespace Vva.Lending.Exclusive
open Calls

def apart (a b : Ref) : Bool :=
  a.storage != b.storage || (!(a.path.isPrefixOf b.path) && !(b.path.isPrefixOf a.path))

def Unique (s : Slots n (Value Ref)) (token : Ref) : Prop :=
  ∀ i j, s i = some (.ref token) → s j = some (.ref token) → i = j

private theorem from_clear (s : Slots n α) (src j : Fin n) (v : α)
    (h : setSlot s src none j = some v) : j ≠ src ∧ s j = some v := by
  by_cases eq : j = src
  · simp [setSlot, eq] at h
  · exact ⟨eq, by simpa [setSlot, eq] using h⟩

private theorem unique_move (s : Slots n (Value Ref)) (token : Ref) (src dst : Fin n)
    (v : Value Ref) (hv : s src = some v) (u : Unique s token) :
    Unique (setSlot (setSlot s src none) dst (some v)) token := by
  intro i j hi hj
  by_cases ei : i = dst <;> by_cases ej : j = dst
  · exact ei.trans ej.symm
  · simp [setSlot, ei] at hi
    rw [hi] at hv
    have held := from_clear s src j (.ref token) (by simpa [setSlot, ej] using hj)
    exact False.elim (held.1 (u j src held.2 hv))
  · simp [setSlot, ej] at hj
    rw [hj] at hv
    have held := from_clear s src i (.ref token) (by simpa [setSlot, ei] using hi)
    exact False.elim (held.1 (u i src held.2 hv))
  · have a := from_clear s src i (.ref token) (by simpa [setSlot, ei] using hi)
    have b := from_clear s src j (.ref token) (by simpa [setSlot, ej] using hj)
    exact u i j a.2 b.2

private theorem moved (s t : Slots n (Value Ref)) (token : Ref) (a d : Fin n) (u : Unique s token)
    (ok : (do put (setSlot s a none) d (← s a)) = some t) : Unique t token := by
  cases hv : s a with
  | none => simp [hv] at ok
  | some v =>
    cases hd : setSlot s a none d with
    | some z => simp [hv, put, hd] at ok
    | none =>
      simp [hv, put, hd] at ok
      exact ok ▸ unique_move s token a d v hv u

theorem initial_unique (n : Nat) (env token : Ref) (diff : env ≠ token) :
    Unique (inputs n 2 (actuals env token)) token := by
  have only (i : Fin n) (h : inputs n 2 (actuals env token) i = some (.ref token)) : i.val = 1 := by
    by_cases bound : i.val < 2
    · by_cases zero : i.val = 0
      · simp [inputs, bound, actuals, zero, diff] at h
      · omega
    · simp [inputs, bound] at h
  exact fun i j hi hj => Fin.ext ((only i hi).trans (only j hj).symm)


theorem linear_step (s t : Slots n (Value Ref)) (token : Ref) (op : Op n)
    (linear : linearOp op = true) (ok : stepLoan Ref.child s op = some t) (u : Unique s token) :
    Unique t token := by
  cases op with
  | copy d a => simp [linearOp] at linear
  | index d i => simp [linearOp] at linear
  | child d a k => simp [linearOp] at linear
  | move d a => exact moved _ _ _ _ _ u ok
  | assign a d =>
    by_cases eq : a = d
    · simp [stepLoan, eq] at ok
    · exact moved _ _ _ _ _ u (by simpa [stepLoan, eq] using ok)
  | drop a =>
    cases hv : s a with
    | none => simp [stepLoan, hv] at ok
    | some v =>
      simp [stepLoan, hv] at ok
      subst t
      exact fun i j hi hj => u _ _ (from_clear _ _ _ _ hi).2 (from_clear _ _ _ _ hj).2

/-- For any executed prefix made of moves, assignments and drops, a token
    which had at most one carrier still has at most one carrier. -/
theorem linear_prefix (s t : Slots n (Value Ref)) (token : Ref) (code : List (Op n))
    (linear : code.all linearOp = true)
    (ok : code.foldlM (stepLoan Ref.child) s = some t) (u : Unique s token) : Unique t token := by
  induction code generalizing s with
  | nil =>
    change some s = some t at ok
    exact (Option.some.inj ok) ▸ u
  | cons op rest ih =>
    simp only [List.all_cons, Bool.and_eq_true] at linear
    cases h : stepLoan Ref.child s op with
    | none => simp [List.foldlM, h] at ok
    | some next => exact ih next linear.2 (by simpa [List.foldlM, h] using ok) (linear_step _ _ _ _ linear.1 h u)

def separated (s : Site) (pre : Slots s.n Ref) (outside : List Ref) (token : Ref) : Bool :=
  outside.all (apart token) &&
  (List.finRange s.n).all (fun i => i == s.second || (pre i).all (apart token))

/-- The two formal arguments of the accepted inner closure are its shared
    environment and an exclusive reference. Only move-only identity qualifies. -/
def transferExact (s : Site) (pre : Slots s.n Ref) (outside : List Ref)
    (ends : Storage → Nat) (now deadline : Nat) : Option (Slots s.n Ref) := do
  guard (s.body.contract == ⟨.exact, 1⟩ && moveOnly s.body && infer s.body == some ⟨1, []⟩)
  let a ← pre s.first
  let rest := setSlot pre s.first none
  let b ← rest s.second
  guard (a.permission == .shared && b.permission == .exclusive && separated s pre outside b)
  guard (now < deadline && deadline ≤ b.expires && deadline ≤ ends b.storage)
  let v ← executeRefs s.body (actuals a b)
  put (setSlot rest s.second none) s.dst { v with expires := deadline }

private theorem same_result (p : Body) (env token : Ref) (hi : infer p = some ⟨1, []⟩) :
    executeRefs p (actuals env token) = some token := by
  rw [← callee_substitution, hi]
  simp [instantiate, actuals]

theorem exclusive_result (s : Site) (pre post : Slots s.n Ref) (outside : List Ref)
    (ends : Storage → Nat) (now deadline : Nat) (ok : transferExact s pre outside ends now deadline = some post) :
    ∃ token, pre s.second = some token ∧ token.permission = .exclusive ∧
      now < deadline ∧ deadline ≤ token.expires ∧ deadline ≤ ends token.storage ∧
      post s.dst = some { token with expires := deadline } ∧
      (∀ other ∈ outside, apart token other = true) ∧
      ∀ i other, i ≠ s.dst → post i = some other → apart token other = true := by
  by_cases shape : s.body.contract = ⟨.exact, 1⟩ ∧ moveOnly s.body = true ∧ infer s.body = some ⟨1, []⟩
  · obtain ⟨hc, hm, hi⟩ := shape
    cases ha : pre s.first with
    | none => simp [transferExact, hc, hm, hi, ha, guard] at ok
    | some env =>
      by_cases same : s.second = s.first
      · simp [transferExact, hc, hm, hi, ha, same, setSlot, guard] at ok
      · cases hb : pre s.second with
        | none => simp [transferExact, hc, hm, hi, ha, hb, same, setSlot, guard] at ok
        | some b =>
          have ht : setSlot pre s.first none s.second = some b := by simp [setSlot, hb, same]
          by_cases valid : env.permission = .shared ∧ b.permission = .exclusive ∧ separated s pre outside b = true
          · obtain ⟨henv, hbperm, sep⟩ := valid
            by_cases times : now < deadline ∧ deadline ≤ b.expires ∧ deadline ≤ ends b.storage
            · obtain ⟨hn, hp, he⟩ := times
              simp [transferExact, hc, hm, hi, ha, ht, guard, henv, hbperm, sep, hn, hp, he,
                same_result _ _ _ hi] at ok
              let rest := setSlot (setSlot pre s.first none) s.second none
              rw [← hbperm] at ok
              change put rest s.dst { b with expires := deadline } = some post at ok
              cases hd : rest s.dst with
              | some _ => simp [put, hd] at ok
              | none =>
                simp [put, hd] at ok
                subst post
                simp only [separated, Bool.and_eq_true, List.all_eq_true] at sep
                refine ⟨b, rfl, hbperm, hn, hp, he, by simp [setSlot], sep.1, ?_⟩
                intro i v ne present
                have firstClear := from_clear (setSlot pre s.first none) s.second i v
                  (by simpa [setSlot, ne, rest] using present)
                have secondClear := from_clear pre s.first i v firstClear.2
                have test := sep.2 i (by simp [List.finRange])
                simpa [firstClear.1, secondClear.2] using test
            · simp [transferExact, hc, hm, hi, ha, ht, henv, hbperm, sep, times,
                guard, failure, Bool.and_assoc] at ok
          · simp [transferExact, hc, hm, hi, ha, ht, valid, guard, failure, Bool.and_assoc] at ok
  · simp [transferExact, shape, guard, failure, Bool.and_assoc] at ok

#print axioms linear_prefix
#print axioms exclusive_result
end Vva.Lending.Exclusive
