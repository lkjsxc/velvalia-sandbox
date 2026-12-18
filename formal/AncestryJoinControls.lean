import AncestryJoinSound

/-!
# Ancestry join controls

Finite positive and negative controls and independent semantic
countermodels. Every semantic negative states represented inputs, the actual
weakened output, and a refutation from the independent ghost history. Positive
base representations use `representsB`, a Boolean checker proved sound
against `Represents`; joined representations come from
`join_certificate_sound`, never from the checker.
-/

namespace Vva.AncestryJoin

/-! ## A sound checker for finite positive witnesses -/

def memB {α : Type} [DecidableEq α] (x : α) (xs : List α) : Bool := xs.any (eqb x)

theorem memB_sound {α : Type} [DecidableEq α] {x : α} {xs : List α}
    (h : memB x xs = true) : x ∈ xs := by
  obtain ⟨y, hy, e⟩ := List.any_eq_true.1 h
  exact (eqb_iff.1 e) ▸ hy

theorem memB_complete {α : Type} [DecidableEq α] {x : α} {xs : List α}
    (h : x ∈ xs) : memB x xs = true :=
  List.any_eq_true.2 ⟨x, h, eqb_self x⟩

theorem implB {a b : Bool} (h : (!a || b) = true) (ha : a = true) : b = true := by
  rw [ha] at h; simpa using h

def actualB (r : ConcreteRef) (c : Cell) : Bool :=
  eqb c.allocation r.address.allocation && prefixB r.address.fields c.fields

theorem actualB_sound {w : World} {r : ConcreteRef} {c : Cell} (hc : c ∈ w.cells)
    (h : actualB r c = true) : ActualCell w r c := by
  simp only [actualB, Bool.and_eq_true, eqb_iff, prefixB_iff] at h
  exact ⟨hc, h.1, h.2⟩

theorem actualB_complete {w : World} {r : ConcreteRef} {c : Cell}
    (h : ActualCell w r c) : actualB r c = true := by
  simp only [actualB, Bool.and_eq_true, eqb_iff, prefixB_iff]
  exact ⟨h.2.1, h.2.2⟩

def denoteB (w : World) (s : SourceBound) (c : Cell) : Bool :=
  eqb c.allocation (w.allocOf s.origin.localId) && prefixB s.origin.fields c.fields

theorem denoteB_sound {w : World} {s : SourceBound} {c : Cell} (hc : c ∈ w.cells)
    (h : denoteB w s c = true) : Denote w s c := by
  simp only [denoteB, Bool.and_eq_true, eqb_iff, prefixB_iff] at h
  exact ⟨hc, h.1, h.2⟩

theorem denoteB_complete {w : World} {s : SourceBound} {c : Cell}
    (h : Denote w s c) : denoteB w s c = true := by
  simp only [denoteB, Bool.and_eq_true, eqb_iff, prefixB_iff]
  exact ⟨h.2.1, h.2.2⟩

def matchesB (w : World) (s : SourceBound) (a : Cell) : Bool :=
  eqb a.allocation (w.allocOf s.origin.localId) &&
    (if s.exact then eqb a.fields s.origin.fields else prefixB s.origin.fields a.fields)

theorem matchesB_sound {w : World} {s : SourceBound} {a : Cell}
    (h : matchesB w s a = true) : SourceMatches w s a := by
  simp only [matchesB, Bool.and_eq_true, eqb_iff] at h
  refine ⟨h.1, ?_⟩
  have h2 := h.2
  cases e : s.exact
  · simp only [e, Bool.false_eq_true, if_false, prefixB_iff] at h2 ⊢; exact h2
  · simp only [e, if_true, eqb_iff] at h2 ⊢; exact h2

def permitB (w : World) (p : Parent) (c : Cell) : Bool :=
  p.definite && (p.only.isEmpty || p.only.any (fun b => denoteB w b c))

theorem permitB_complete {w : World} {p : Parent} {c : Cell}
    (h : PermitCell w p c) : permitB w p c = true := by
  obtain ⟨d, e | ⟨b, hb, den⟩⟩ := h
  · simp [permitB, d, e]
  · simp only [permitB, d, Bool.true_and, Bool.or_eq_true, List.any_eq_true]
    exact Or.inr ⟨b, hb, denoteB_complete den⟩

def ancestorB (edges : List (Nat × Nat)) : Nat → Nat → Nat → Bool
  | 0, _, _ => false
  | n + 1, child, parent =>
      edges.any (fun e => eqb e.1 child && (eqb e.2 parent || ancestorB edges n e.2 parent))

theorem ancestorB_sound {edges : List (Nat × Nat)} :
    ∀ {n child parent : Nat}, ancestorB edges n child parent = true →
      Ancestor edges child parent
  | 0, _, _, h => by simp [ancestorB] at h
  | n + 1, child, parent, h => by
      simp only [ancestorB, List.any_eq_true, Bool.and_eq_true, Bool.or_eq_true,
        eqb_iff] at h
      obtain ⟨⟨a, b⟩, he, ea, hb⟩ := h
      simp only at ea hb
      subst ea
      rcases hb with eb | hb
      · subst eb; exact .direct he
      · exact .step he (ancestorB_sound hb)

def keyB (k : ParentKey) (b : Blocker) : Bool := eqb (phaseOf k) b.phase

theorem keyB_complete {k : ParentKey} {b : Blocker} (h : MatchesKey k b) : keyB k b = true :=
  eqb_iff.2 h

theorem keyB_sound {k : ParentKey} {b : Blocker} (h : keyB k b = true) : MatchesKey k b :=
  eqb_iff.1 h

def neededB (s : Sigma) (r : ConcreteRef) (b : Blocker) : Bool := memB (r.token, b.token) s.needs

def uniqueB {α β : Type} [DecidableEq α] [DecidableEq β] (key : α → β) (xs : List α) : Bool :=
  xs.all (fun a => xs.all (fun b => !(eqb (key a) (key b)) || eqb a b))

theorem uniqueB_sound {α β : Type} [DecidableEq α] [DecidableEq β] {key : α → β}
    {xs : List α} (h : uniqueB key xs = true) : UniqueBy key xs := by
  intro a ha b hb e
  exact eqb_iff.1 (implB (List.all_eq_true.1 (List.all_eq_true.1 h a ha) b hb) (eqb_iff.2 e))

def cellsEqB (w : World) (r : ConcreteRef) (b : Blocker) : Bool :=
  b.cells.all (fun c => memB c w.cells && actualB r c) &&
    w.cells.all (fun c => !(actualB r c) || memB c b.cells)

theorem cellsEqB_sound {w : World} {r : ConcreteRef} {b : Blocker}
    (h : cellsEqB w r b = true) : ∀ c, c ∈ b.cells ↔ ActualCell w r c := by
  simp only [cellsEqB, Bool.and_eq_true, List.all_eq_true] at h
  intro c
  constructor
  · intro hc
    have := h.1 c hc
    exact actualB_sound (memB_sound this.1) this.2
  · intro actual
    exact memB_sound (implB (h.2 c actual.1) (actualB_complete actual))

def fuel (s : Sigma) : Nat := s.borrowEdges.length

def liveOwnerB (w : World) (s : Sigma) (b : Blocker) : Bool :=
  match b.phase with
  | .live h => s.refs.any (fun r => eqb r.holder h && eqb r.token b.token &&
      eqb r.mutable b.mutable && cellsEqB w r b)
  | .retired _ _ => true

def retiredKeptB (s : Sigma) (b : Blocker) : Bool :=
  match b.phase with
  | .retired _ _ => s.refs.any (fun r => neededB s r b)
  | .live _ => true

def ghostB (w : World) (s : Sigma) : Bool :=
  uniqueB ConcreteRef.holder s.refs && uniqueB ConcreteRef.token s.refs &&
  uniqueB Blocker.token s.blockers && uniqueB Blocker.phase s.blockers &&
  s.refs.all (fun r => memB r.address w.cells) &&
  s.blockers.all (fun b => b.cells.all (fun c => memB c w.cells)) &&
  s.borrowEdges.all (fun e => decide (e.2 < e.1)) &&
  s.refs.all (fun r => s.blockers.any (fun b => eqb b.token r.token &&
    eqb b.phase (.live r.holder) && eqb b.mutable r.mutable && cellsEqB w r b)) &&
  s.blockers.all (liveOwnerB w s) &&
  s.refs.all (fun r => s.blockers.all (fun b =>
    !(neededB s r b) || ancestorB s.borrowEdges (fuel s) r.token b.token)) &&
  s.blockers.all (retiredKeptB s)

theorem ghostB_sound {w : World} {s : Sigma} (h : ghostB w s = true) : GhostWF w s := by
  simp only [ghostB, Bool.and_eq_true, List.all_eq_true] at h
  obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, h7⟩, h8⟩, h9⟩, h10⟩, h11⟩ := h
  refine ⟨uniqueB_sound h1, uniqueB_sound h2, uniqueB_sound h3, uniqueB_sound h4,
    fun r hr => memB_sound (h5 r hr), fun b hb c hc => memB_sound (h6 b hb c hc),
    fun e he => by simpa using h7 e he, ?_, ?_, ?_, ?_⟩
  · intro r hr
    obtain ⟨b, hb, e⟩ := List.any_eq_true.1 (h8 r hr)
    simp only [Bool.and_eq_true, eqb_iff] at e
    exact ⟨b, hb, e.1.1.1, e.1.1.2, e.1.2, cellsEqB_sound e.2⟩
  · intro b hb holder phase
    have := h9 b hb
    simp only [liveOwnerB, phase, List.any_eq_true, Bool.and_eq_true, eqb_iff] at this
    obtain ⟨r, hr, e⟩ := this
    exact ⟨r, hr, e.1.1.1, e.1.1.2, e.1.2, cellsEqB_sound e.2⟩
  · intro r hr b hb need
    exact ancestorB_sound (implB (h10 r hr b hb) (memB_complete need))
  · intro b hb holder i phase
    have := h11 b hb
    simp only [retiredKeptB, phase, List.any_eq_true] at this
    obtain ⟨r, hr, e⟩ := this
    exact ⟨r, hr, memB_sound e⟩

def coversCellsB (w : World) (ss : List SourceBound) (cs : List Cell) : Bool :=
  cs.all (fun c => memB c w.cells && ss.any (fun b => denoteB w b c))

theorem coversCellsB_sound {w : World} {ss : List SourceBound} {cs : List Cell}
    (h : coversCellsB w ss cs = true) : CoversCells w ss cs := by
  intro c hc
  have := List.all_eq_true.1 h c hc
  simp only [Bool.and_eq_true, List.any_eq_true] at this
  obtain ⟨m, b, hb, d⟩ := this
  exact ⟨b, hb, denoteB_sound (memB_sound m) d⟩

def restrictionB (w : World) (a : AState) (k : ParentKey) (b : Blocker) : Bool :=
  match k.retired with
  | none => a.loans.any (fun l => eqb l.holder k.holder &&
      coversCellsB w l.sources b.cells && (!b.mutable || l.mutable))
  | some old => coversCellsB w old.sources b.cells && (!b.mutable || old.mutable)

theorem restrictionB_sound {w : World} {a : AState} {k : ParentKey} {b : Blocker}
    (h : restrictionB w a k b = true) : RestrictionCovers w a k b := by
  unfold restrictionB at h
  unfold RestrictionCovers
  split at h
  next e =>
    rw [e]
    obtain ⟨l, hl, e2⟩ := List.any_eq_true.1 h
    simp only [Bool.and_eq_true, eqb_iff] at e2
    exact ⟨l, hl, e2.1.1, coversCellsB_sound e2.1.2, fun m => implB e2.2 m⟩
  next old e =>
    rw [e]
    simp only [Bool.and_eq_true] at h
    exact ⟨coversCellsB_sound h.1, fun m => implB h.2 m⟩

def representsB (g : Context) (w : World) (a : AState) (s : Sigma) : Bool :=
  a.reachable && stateOK g a && ghostB w s &&
  s.refs.all (fun r => a.loans.any (fun l => eqb l.holder r.holder &&
    eqb l.mutable r.mutable && l.sources.any (fun b => matchesB w b r.address))) &&
  s.refs.all (fun r => a.loans.all (fun l => !(eqb l.holder r.holder) ||
    l.parents.all (fun p => w.cells.all (fun c => !(actualB r c && permitB w p c) ||
      s.blockers.all (fun b => !(keyB p.key b) ||
        ancestorB s.borrowEdges (fuel s) r.token b.token))))) &&
  s.refs.all (fun r => s.blockers.all (fun b => !(neededB s r b) ||
    a.loans.any (fun l => eqb l.holder r.holder &&
      l.parents.any (fun p => keyB p.key b && restrictionB w a p.key b))))

theorem representsB_sound {g : Context} {w : World} {a : AState} {s : Sigma}
    (h : representsB g w a s = true) : Represents g w a s := by
  simp only [representsB, Bool.and_eq_true, List.all_eq_true] at h
  obtain ⟨⟨⟨⟨⟨feasible, shape⟩, ghost⟩, srcs⟩, perms⟩, rests⟩ := h
  refine ⟨feasible, shape, ghostB_sound ghost, ?_, ?_, ?_⟩
  · intro r hr
    obtain ⟨l, hl, e⟩ := List.any_eq_true.1 (srcs r hr)
    simp only [Bool.and_eq_true, eqb_iff, List.any_eq_true] at e
    obtain ⟨⟨lh, lm⟩, b, hb, m⟩ := e
    exact ⟨l, hl, lh, lm, b, hb, matchesB_sound m⟩
  · intro r hr l hl lh p hp c actual permit b hb key
    have h1 := implB (perms r hr l hl) (eqb_iff.2 lh)
    have h2 := List.all_eq_true.1 (List.all_eq_true.1 h1 p hp) c actual.1
    have h3 := implB h2 (by simp [actualB_complete actual, permitB_complete permit])
    exact ancestorB_sound (implB (List.all_eq_true.1 h3 b hb) (keyB_complete key))
  · intro r hr b hb need
    have h1 := implB (rests r hr b hb) (memB_complete need)
    obtain ⟨l, hl, e⟩ := List.any_eq_true.1 h1
    simp only [Bool.and_eq_true, eqb_iff, List.any_eq_true] at e
    obtain ⟨lh, p, hp, k, cov⟩ := e
    exact ⟨l, hl, lh, p, hp, keyB_sound k, restrictionB_sound cov⟩

theorem no_ancestor_of_no_edge {edges : List (Nat × Nat)} {child parent : Nat}
    (missing : ∀ middle, (child, middle) ∉ edges) :
    ¬ Ancestor edges child parent := by
  intro ancestry
  cases ancestry with
  | direct member => exact missing _ member
  | step member _ => exact missing _ member


/-! ## Common finite constructors (blueprint Section 7.1) -/

def owner : Place := { localId := 0, fields := [] }
def h : Place := { localId := 1, fields := [] }
def p : Place := { localId := 2, fields := [] }
def z : Place := { localId := 3, fields := [] }
def leftField : Place := { localId := 0, fields := [0] }
def rightField : Place := { localId := 0, fields := [1] }

def whole : SourceBound := { origin := owner, exact := true }
def first : SourceBound := { origin := leftField, exact := true }
def second : SourceBound := { origin := rightField, exact := true }

def liveKey (holder : Place) : ParentKey := { holder := holder, retired := none }
def grant (key : ParentKey) : Parent := { key := key, definite := true, only := [] }
def possible (key : ParentKey) : Parent := { key := key, definite := false, only := [] }

def row (holder : Place) (mutable : Bool) (sources : List SourceBound)
    (parents : List Parent) : Loan :=
  { holder := holder, mutable := mutable, sources := sources, parents := parents }

def state (rows : List Loan) : AState :=
  let rows := sortBy (fun a b => placeLE a.holder b.holder) rows
  { reachable := true, loans := rows, active := rows.map Loan.holder, absentReferences := [] }

/-- Synthetic site for the finite algebra controls only; never evidence about
    where the production checker ran. -/
def controlSite : JoinSite :=
  { functionIndex := 0, instructionIndex := 8, leftEdge := 6, rightEdge := 3 }

def input (a b : AState) : JoinInput := { site := controlSite, left := a, right := b }
def certificate (candidate : AState) : JoinCertificate :=
  { site := controlSite, candidate := candidate }

def parentAt (a : AState) (holder : Place) (key : ParentKey) : Option Parent :=
  (findLoan a.loans holder).bind (fun l => findParent l.parents key)

def replaceParents (a : AState) (holder : Place) (parents : List Parent) : AState :=
  { a with loans := a.loans.map (fun l =>
      if eqb l.holder holder then { l with parents := parents } else l) }

def scalarContext : Context :=
  { holders := [{ holder := h, mutable := true }, { holder := p, mutable := true }],
    origins := [owner] }

def pairContext : Context :=
  { holders := [{ holder := h, mutable := false }, { holder := p, mutable := true }],
    origins := [owner, leftField, rightField] }

def rootCell : Cell := { allocation := 0, fields := [] }
def leftCell : Cell := { allocation := 0, fields := [0] }
def rightCell : Cell := { allocation := 0, fields := [1] }

def scalarWorld : World :=
  { allocOf := fun n => n, allocInjective := fun hab => hab, cells := [rootCell] }

def pairWorld : World :=
  { allocOf := fun n => n, allocInjective := fun hab => hab,
    cells := [rootCell, leftCell, rightCell] }

def concrete (holder : Place) (token : Nat) (address : Cell) (mutable : Bool) : ConcreteRef :=
  { holder := holder, token := token, address := address, mutable := mutable }

def liveBlocker (holder : Place) (token : Nat) (cells : List Cell) (mutable : Bool) : Blocker :=
  { token := token, phase := .live holder, cells := cells, mutable := mutable }

theorem parentAt_mem {a : AState} {holder : Place} {key : ParentKey} {q : Parent}
    (e : parentAt a holder key = some q) :
    ∃ l ∈ a.loans, l.holder = holder ∧ q ∈ l.parents ∧ q.key = key := by
  unfold parentAt at e
  cases hl : findLoan a.loans holder with
  | none => rw [hl] at e; cases e
  | some l =>
      rw [hl] at e
      obtain ⟨lh, lm⟩ := findLoan_some hl
      obtain ⟨qk, qm⟩ := findParent_some e
      exact ⟨l, lm, lh, qm, qk⟩

/-- Extract the ancestry obligation an unrestricted parent imposes. -/
theorem forced_ancestry {g : Context} {w : World} {a : AState} {s : Sigma}
    (rep : Represents g w a s) {r : ConcreteRef} (hr : r ∈ s.refs) {key : ParentKey}
    (hq : parentAt a r.holder key = some (grant key)) {c : Cell} (actual : ActualCell w r c)
    {b : Blocker} (hb : b ∈ s.blockers) (mk : MatchesKey key b) :
    Ancestor s.borrowEdges r.token b.token := by
  obtain ⟨l, hl, lh, qm, -⟩ := parentAt_mem hq
  exact rep.permissions r hr l hl lh (grant key) qm c actual ⟨rfl, Or.inl rfl⟩ b hb mk

theorem joined_represents {g : Context} {w : World} {a b : AState} {s : Sigma}
    (valid : validateJoin g (input a b) (certificate (joinState a b)) = true)
    (rep : Represents g w a s ∨ Represents g w b s) :
    Represents g w (joinState a b) s :=
  join_certificate_sound g w (input a b) (certificate (joinState a b)) valid s rep

/-! ## Flattening source support (Section 7.2) -/

def leftAncestry : AState := state
  [row h true [whole] [grant (liveKey p)], row p true [whole] []]

def rightAncestry : AState := state
  [row h true [whole] [], row p true [whole] [grant (liveKey h)]]

def joinedAncestry : AState := joinState leftAncestry rightAncestry

/-- Actual weakened candidate: Boolean-union permission, key retained. -/
def flatUnionCandidate : AState :=
  replaceParents joinedAncestry h [grant (liveKey p)]

def sigmaLeft : Sigma :=
  { refs := [concrete h 2 rootCell true, concrete p 1 rootCell true]
    blockers := [liveBlocker h 2 [rootCell] true, liveBlocker p 1 [rootCell] true]
    borrowEdges := [(2, 1)]
    needs := [(2, 1)] }

def sigmaRight : Sigma :=
  { refs := [concrete h 1 rootCell true, concrete p 2 rootCell true]
    blockers := [liveBlocker h 1 [rootCell] true, liveBlocker p 2 [rootCell] true]
    borrowEdges := [(2, 1)]
    needs := [(2, 1)] }

theorem wrong_way_no_ancestor : ¬ Ancestor [(2, 1)] 1 2 := by
  apply no_ancestor_of_no_edge
  intro middle member
  simp at member

theorem flattening_finite :
    stateOK scalarContext leftAncestry = true ∧
    stateOK scalarContext rightAncestry = true ∧
    parentAt joinedAncestry h (liveKey p) = some (possible (liveKey p)) ∧
    validateJoin scalarContext (input leftAncestry rightAncestry)
      (certificate joinedAncestry) = true ∧
    covers (grant (liveKey p)) whole = true ∧
    validateJoin scalarContext (input leftAncestry rightAncestry)
      (certificate flatUnionCandidate) = false := by
  decide +kernel

def FlattenCounterexample : Prop :=
  Represents scalarContext scalarWorld leftAncestry sigmaLeft ∧
  Represents scalarContext scalarWorld rightAncestry sigmaRight ∧
  Represents scalarContext scalarWorld joinedAncestry sigmaRight ∧
  ¬ Represents scalarContext scalarWorld flatUnionCandidate sigmaRight

theorem rep_leftAncestry : Represents scalarContext scalarWorld leftAncestry sigmaLeft :=
  representsB_sound (by decide +kernel)

theorem rep_rightAncestry : Represents scalarContext scalarWorld rightAncestry sigmaRight :=
  representsB_sound (by decide +kernel)

theorem flattening_counterexample : FlattenCounterexample := by
  refine ⟨rep_leftAncestry, rep_rightAncestry,
    joined_represents flattening_finite.2.2.2.1 (Or.inr rep_rightAncestry), ?_⟩
  intro rep
  exact wrong_way_no_ancestor (forced_ancestry rep (r := concrete h 1 rootCell true)
    (by decide +kernel) (key := liveKey p) (by decide +kernel)
    (c := rootCell) ⟨by decide +kernel, rfl, trivial⟩
    (b := liveBlocker p 2 [rootCell] true) (by decide +kernel) rfl)

/-! ## Narrowing a retired original footprint (Section 7.3) -/

def retiredWholeKey : ParentKey :=
  { holder := p, retired := some { instruction := 17, sources := [whole], mutable := true } }

def retiredNarrowKey : ParentKey :=
  { holder := p, retired := some { instruction := 17, sources := [first], mutable := true } }

def retiredState : AState := state [row h false [first] [grant retiredWholeKey]]

def retiredJoined : AState := joinState retiredState retiredState

def narrowedCandidate : AState := replaceParents retiredJoined h [grant retiredNarrowKey]

/-- The same historical phase with exclusivity cleared: a mode mutation. -/
def sharedRetiredKey : ParentKey :=
  { holder := p, retired := some { instruction := 17, sources := [whole], mutable := false } }

def sharedCandidate : AState := replaceParents retiredJoined h [grant sharedRetiredKey]

def sigmaRetired : Sigma :=
  { refs := [concrete h 2 leftCell false]
    blockers :=
      [liveBlocker h 2 [leftCell] false,
       { token := 1, phase := .retired p 17, cells := [rootCell, leftCell, rightCell],
         mutable := true }]
    borrowEdges := [(2, 1)]
    needs := [(2, 1)] }

theorem retired_footprint_finite :
    overlapsB whole second = true ∧ overlapsB first second = false ∧
    validateJoin pairContext (input retiredState retiredState)
      (certificate retiredJoined) = true ∧
    validateJoin pairContext (input retiredState retiredState)
      (certificate narrowedCandidate) = false ∧
    validateJoin pairContext (input retiredState retiredState)
      (certificate sharedCandidate) = false := by
  decide +kernel

def RetiredFootprintCounterexample : Prop :=
  Represents pairContext pairWorld retiredState sigmaRetired ∧
  Represents pairContext pairWorld retiredJoined sigmaRetired ∧
  ¬ Represents pairContext pairWorld narrowedCandidate sigmaRetired

theorem rep_retiredState : Represents pairContext pairWorld retiredState sigmaRetired :=
  representsB_sound (by decide +kernel)

/-- The narrowed payload cannot cover `rightCell`, which belongs to the
    independently required original footprint. A restriction failure, not a
    new permission. -/
theorem retired_footprint_counterexample : RetiredFootprintCounterexample := by
  refine ⟨rep_retiredState,
    joined_represents retired_footprint_finite.2.2.1 (Or.inl rep_retiredState), ?_⟩
  intro rep
  obtain ⟨l, hl, -, q, hq, -, cov⟩ :=
    rep.restrictions (concrete h 2 leftCell false) (by decide +kernel)
      { token := 1, phase := .retired p 17, cells := [rootCell, leftCell, rightCell],
        mutable := true } (by decide +kernel) (by unfold Needed; decide +kernel)
  have rows : narrowedCandidate.loans = [row h false [first] [grant retiredNarrowKey]] := by
    decide +kernel
  rw [rows, List.mem_singleton] at hl
  subst hl
  simp only [row, List.mem_singleton] at hq
  subst hq
  obtain ⟨bound, hbound, den⟩ := cov.1 rightCell (by decide +kernel)
  simp only [List.mem_singleton] at hbound
  subst hbound
  exact absurd den.2.2.1 (by decide)

/-- The exclusivity-cleared candidate is refuted by the same restriction:
    the exclusive original blocker needs a mutable restriction. -/
theorem retired_mode_counterexample :
    ¬ Represents pairContext pairWorld sharedCandidate sigmaRetired := by
  intro rep
  obtain ⟨l, hl, -, q, hq, -, cov⟩ :=
    rep.restrictions (concrete h 2 leftCell false) (by decide +kernel)
      { token := 1, phase := .retired p 17, cells := [rootCell, leftCell, rightCell],
        mutable := true } (by decide +kernel) (by unfold Needed; decide +kernel)
  have rows : sharedCandidate.loans = [row h false [first] [grant sharedRetiredKey]] := by
    decide +kernel
  rw [rows, List.mem_singleton] at hl
  subst hl
  simp only [row, List.mem_singleton] at hq
  subst hq
  exact absurd (cov.2 rfl) (by decide)

/-! ## Inactive vacuity must not override a possible active blocker (7.4) -/

def absentParentBranch : AState := state [row h true [whole] []]

def sigmaAbsent : Sigma :=
  { refs := [concrete h 1 rootCell true]
    blockers := [liveBlocker h 1 [rootCell] true]
    borrowEdges := []
    needs := [] }

def innerJoined : AState := joinState absentParentBranch rightAncestry
def outerJoined : AState := joinState leftAncestry innerJoined

/-- Mutant normalization: definite initialization used as activity. -/
def innerWithFalseInactivity : AState := { innerJoined with active := [h] }
def badVacuityCandidate : AState := joinState leftAncestry innerWithFalseInactivity

theorem active_vacuity_finite :
    innerJoined.active.any (eqb p) = true ∧
    stateOK scalarContext innerWithFalseInactivity = false ∧
    parentAt outerJoined h (liveKey p) = some (possible (liveKey p)) ∧
    parentAt badVacuityCandidate h (liveKey p) = some (grant (liveKey p)) ∧
    validateJoin scalarContext (input absentParentBranch rightAncestry)
      (certificate innerJoined) = true ∧
    validateJoin scalarContext (input leftAncestry innerJoined)
      (certificate outerJoined) = true ∧
    validateJoin scalarContext (input leftAncestry innerJoined)
      (certificate badVacuityCandidate) = false ∧
    validateJoin scalarContext (input leftAncestry innerWithFalseInactivity)
      (certificate badVacuityCandidate) = false := by
  decide +kernel

def ActiveVacuityCounterexample : Prop :=
  Represents scalarContext scalarWorld leftAncestry sigmaLeft ∧
  Represents scalarContext scalarWorld absentParentBranch sigmaAbsent ∧
  Represents scalarContext scalarWorld rightAncestry sigmaRight ∧
  Represents scalarContext scalarWorld innerJoined sigmaRight ∧
  Represents scalarContext scalarWorld outerJoined sigmaRight ∧
  ¬ Represents scalarContext scalarWorld badVacuityCandidate sigmaRight

theorem rep_absentParentBranch :
    Represents scalarContext scalarWorld absentParentBranch sigmaAbsent :=
  representsB_sound (by decide +kernel)

theorem active_vacuity_counterexample : ActiveVacuityCounterexample := by
  have inner : Represents scalarContext scalarWorld innerJoined sigmaRight :=
    joined_represents active_vacuity_finite.2.2.2.2.1 (Or.inr rep_rightAncestry)
  refine ⟨rep_leftAncestry, rep_absentParentBranch, rep_rightAncestry, inner,
    joined_represents active_vacuity_finite.2.2.2.2.2.1 (Or.inr inner), ?_⟩
  intro rep
  exact wrong_way_no_ancestor (forced_ancestry rep (r := concrete h 1 rootCell true)
    (by decide +kernel) (key := liveKey p) active_vacuity_finite.2.2.2.1
    (c := rootCell) ⟨by decide +kernel, rfl, trivial⟩
    (b := liveBlocker p 2 [rootCell] true) (by decide +kernel) rfl)

/-! ## Retired-vacuity guard and genuine vacuity (7.5, 7.8) -/

def genuineVacuity : AState := joinState leftAncestry absentParentBranch

/-- The deleted-retired-guard mutant of `vacuousParents`. -/
def vacuousRetired (parents other : List Parent) (active : List Place) : List Parent :=
  other.foldl (fun acc link =>
    if !(active.any (eqb link.key.holder)) && (findParent acc link.key).isNone then
      acc ++ [{ link with definite := true, only := [] }]
    else acc) parents

def retiredVacuityContext : Context :=
  { holders := [{ holder := h, mutable := true }, { holder := p, mutable := true },
                { holder := z, mutable := true }]
    origins := [owner] }

def retiredVacuityLeft : AState := state [row h true [whole] [grant retiredWholeKey]]

def retiredVacuityRight : AState := state
  [row h true [whole] [],
   row z true [whole] [grant retiredWholeKey, grant (liveKey h)]]

def retiredVacuityGood : AState := joinState retiredVacuityLeft retiredVacuityRight

def retiredVacuityBad : AState :=
  let leftParents := vacuousRetired [grant retiredWholeKey] [] retiredVacuityLeft.active
  let rightParents := vacuousRetired [] [grant retiredWholeKey] retiredVacuityRight.active
  replaceParents retiredVacuityGood h (joinParents leftParents [whole] rightParents [whole])

def sigmaRetiredVacuityLeft : Sigma :=
  { refs := [concrete h 3 rootCell true]
    blockers := [liveBlocker h 3 [rootCell] true,
      { token := 2, phase := .retired p 17, cells := [rootCell], mutable := true }]
    borrowEdges := [(3, 2)]
    needs := [(3, 2)] }

def sigmaRetiredVacuityRight : Sigma :=
  { refs := [concrete h 1 rootCell true, concrete z 3 rootCell true]
    blockers := [liveBlocker h 1 [rootCell] true, liveBlocker z 3 [rootCell] true,
      { token := 2, phase := .retired p 17, cells := [rootCell], mutable := true }]
    borrowEdges := [(2, 1), (3, 2)]
    needs := [(3, 2), (3, 1)] }

theorem vacuity_finite :
    vacuousParents [] [grant (liveKey p)] [h, p] = [] ∧
    vacuousParents [] [grant (liveKey p)] [h] = [grant (liveKey p)] ∧
    vacuousParents [] [grant retiredWholeKey] [h] = [] ∧
    vacuousRetired [] [grant retiredWholeKey] [h] = [grant retiredWholeKey] ∧
    parentAt genuineVacuity h (liveKey p) = some (grant (liveKey p)) ∧
    validateJoin scalarContext (input leftAncestry absentParentBranch)
      (certificate genuineVacuity) = true ∧
    parentAt retiredVacuityGood h retiredWholeKey = some (possible retiredWholeKey) ∧
    parentAt retiredVacuityBad h retiredWholeKey = some (grant retiredWholeKey) ∧
    validateJoin retiredVacuityContext (input retiredVacuityLeft retiredVacuityRight)
      (certificate retiredVacuityGood) = true ∧
    validateJoin retiredVacuityContext (input retiredVacuityLeft retiredVacuityRight)
      (certificate retiredVacuityBad) = false := by
  decide +kernel

def GenuineVacuityPositive : Prop :=
  Represents scalarContext scalarWorld leftAncestry sigmaLeft ∧
  Represents scalarContext scalarWorld absentParentBranch sigmaAbsent ∧
  Represents scalarContext scalarWorld genuineVacuity sigmaLeft ∧
  Represents scalarContext scalarWorld genuineVacuity sigmaAbsent

/-- On the absent path no concrete blocker matches `Live(p)`; no ancestry edge
    is inserted into `sigmaAbsent`. -/
theorem genuine_vacuity_positive : GenuineVacuityPositive :=
  ⟨rep_leftAncestry, rep_absentParentBranch,
   joined_represents vacuity_finite.2.2.2.2.2.1 (Or.inl rep_leftAncestry),
   joined_represents vacuity_finite.2.2.2.2.2.1 (Or.inr rep_absentParentBranch)⟩

def RetiredVacuityCounterexample : Prop :=
  Represents retiredVacuityContext scalarWorld retiredVacuityLeft sigmaRetiredVacuityLeft ∧
  Represents retiredVacuityContext scalarWorld retiredVacuityRight sigmaRetiredVacuityRight ∧
  Represents retiredVacuityContext scalarWorld retiredVacuityGood sigmaRetiredVacuityRight ∧
  ¬ Represents retiredVacuityContext scalarWorld retiredVacuityBad sigmaRetiredVacuityRight

theorem rep_retiredVacuityRight :
    Represents retiredVacuityContext scalarWorld retiredVacuityRight sigmaRetiredVacuityRight :=
  representsB_sound (by decide +kernel)

/-- The right history has no outgoing edge from token 1, so the false
    `h -> retired p` exemption is impossible. -/
theorem retired_vacuity_counterexample : RetiredVacuityCounterexample := by
  refine ⟨representsB_sound (by decide +kernel), rep_retiredVacuityRight,
    joined_represents vacuity_finite.2.2.2.2.2.2.2.2.1 (Or.inr rep_retiredVacuityRight), ?_⟩
  intro rep
  have ancestry := forced_ancestry rep (r := concrete h 1 rootCell true)
    (by decide +kernel) (key := retiredWholeKey) vacuity_finite.2.2.2.2.2.2.2.1
    (c := rootCell) ⟨by decide +kernel, rfl, trivial⟩
    (b := { token := 2, phase := .retired p 17, cells := [rootCell], mutable := true })
    (by decide +kernel) rfl
  refine no_ancestor_of_no_edge ?_ ancestry
  intro middle member
  simp [sigmaRetiredVacuityRight, concrete] at member

/-! ## Source-disjoint qualified support (7.5, 7.8) -/

def disjointLeft : AState := state
  [row h false [first] [grant (liveKey p)], row p true [first] []]

def disjointRight : AState := state
  [row h false [second] [], row p true [first] []]

def disjointJoined : AState := joinState disjointLeft disjointRight

def qualifiedFirst : Parent := { key := liveKey p, definite := true, only := [first] }

def sigmaDisjointLeft : Sigma :=
  { refs := [concrete h 2 leftCell false, concrete p 1 leftCell true]
    blockers := [liveBlocker h 2 [leftCell] false, liveBlocker p 1 [leftCell] true]
    borrowEdges := [(2, 1)]
    needs := [(2, 1)] }

def sigmaDisjointRight : Sigma :=
  { refs := [concrete h 2 rightCell false, concrete p 1 leftCell true]
    blockers := [liveBlocker h 2 [rightCell] false, liveBlocker p 1 [leftCell] true]
    borrowEdges := []
    needs := [] }

/-- Clearing every parent permission: a reject-all weakening. -/
def clearedDisjoint : AState := replaceParents disjointJoined h [possible (liveKey p)]

def DisjointSupportPositive : Prop :=
  parentAt disjointJoined h (liveKey p) = some qualifiedFirst ∧
  covers qualifiedFirst first = true ∧ covers qualifiedFirst second = false ∧
  validateJoin pairContext (input disjointLeft disjointRight)
    (certificate disjointJoined) = true ∧
  validateJoin pairContext (input disjointLeft disjointRight)
    (certificate clearedDisjoint) = false ∧
  Represents pairContext pairWorld disjointLeft sigmaDisjointLeft ∧
  Represents pairContext pairWorld disjointRight sigmaDisjointRight ∧
  Represents pairContext pairWorld disjointJoined sigmaDisjointLeft ∧
  Represents pairContext pairWorld disjointJoined sigmaDisjointRight

theorem disjoint_finite :
    parentAt disjointJoined h (liveKey p) = some qualifiedFirst ∧
    covers qualifiedFirst first = true ∧ covers qualifiedFirst second = false ∧
    validateJoin pairContext (input disjointLeft disjointRight)
      (certificate disjointJoined) = true ∧
    validateJoin pairContext (input disjointLeft disjointRight)
      (certificate clearedDisjoint) = false := by
  decide +kernel

theorem disjoint_support_positive : DisjointSupportPositive := by
  have l : Represents pairContext pairWorld disjointLeft sigmaDisjointLeft :=
    representsB_sound (by decide +kernel)
  have r : Represents pairContext pairWorld disjointRight sigmaDisjointRight :=
    representsB_sound (by decide +kernel)
  obtain ⟨f1, f2, f3, f4, f5⟩ := disjoint_finite
  exact ⟨f1, f2, f3, f4, f5, l, r, joined_represents f4 (Or.inl l),
    joined_represents f4 (Or.inr r)⟩

/-! ## Regrouping and operand order (7.7): safety, not precision equality -/

/-- Operand reversal preserves representation by the same theorem. -/
theorem operand_swap_sound :
    Represents scalarContext scalarWorld (joinState rightAncestry leftAncestry) sigmaLeft ∧
    Represents scalarContext scalarWorld (joinState rightAncestry leftAncestry) sigmaRight := by
  have v : validateJoin scalarContext (input rightAncestry leftAncestry)
      (certificate (joinState rightAncestry leftAncestry)) = true := by decide +kernel
  exact ⟨joined_represents v (Or.inr rep_leftAncestry),
    joined_represents v (Or.inl rep_rightAncestry)⟩

/-- Either nesting of three inputs preserves every represented alternative. -/
theorem regrouping_sound :
    Represents scalarContext scalarWorld (joinState leftAncestry innerJoined) sigmaAbsent ∧
    Represents scalarContext scalarWorld
      (joinState (joinState leftAncestry absentParentBranch) rightAncestry) sigmaAbsent := by
  have inner : Represents scalarContext scalarWorld innerJoined sigmaAbsent :=
    joined_represents active_vacuity_finite.2.2.2.2.1 (Or.inl rep_absentParentBranch)
  have v : validateJoin scalarContext (input genuineVacuity rightAncestry)
      (certificate (joinState genuineVacuity rightAncestry)) = true := by decide +kernel
  exact ⟨joined_represents active_vacuity_finite.2.2.2.2.2.1 (Or.inr inner),
    joined_represents v (Or.inl genuine_vacuity_positive.2.2.2)⟩


/-! ## Shape and weak-specification controls (7.6, 7.7) -/

def emptySourceState : AState := state [row h true [] []]
def modeMismatch : AState := state [row h false [whole] []]

theorem shape_controls :
    stateOK scalarContext emptySourceState = false ∧
    compatible leftAncestry modeMismatch = false ∧
    validateJoin scalarContext (input leftAncestry modeMismatch)
      (certificate (joinState leftAncestry modeMismatch)) = false := by
  decide +kernel

/-- The weaker, rejected specification: permissions checked only on one
    chosen source witness of the row. -/
def WeakPermissions (w : World) (a : AState) (s : Sigma) : Prop :=
  ∀ r ∈ s.refs, ∀ l ∈ a.loans, l.holder = r.holder →
    ∃ bound ∈ l.sources, SourceMatches w bound r.address ∧
      ∀ q ∈ l.parents, covers q bound = true →
        ∀ b ∈ s.blockers, MatchesKey q.key b → Ancestor s.borrowEdges r.token b.token

def weakContext : Context :=
  { holders := [{ holder := h, mutable := false }, { holder := p, mutable := false }],
    origins := [owner, leftField, rightField] }

def weakState : AState := state
  [row h false [whole, first] [{ key := liveKey p, definite := true, only := [first] }],
   row p false [first] []]

def sigmaWeak : Sigma :=
  { refs := [concrete h 2 rootCell false, concrete p 1 leftCell false]
    blockers := [liveBlocker h 2 [rootCell, leftCell, rightCell] false,
      liveBlocker p 1 [leftCell] false]
    borrowEdges := []
    needs := [] }

/-- Every `Represents` field except `permissions`. -/
def RepresentsExceptPermissions (g : Context) (w : World) (a : AState) (s : Sigma) : Prop :=
  a.reachable = true ∧ stateOK g a = true ∧ GhostWF w s ∧
  (∀ r ∈ s.refs, ∃ l ∈ a.loans,
    l.holder = r.holder ∧ l.mutable = r.mutable ∧
    ∃ bound ∈ l.sources, SourceMatches w bound r.address) ∧
  (∀ r ∈ s.refs, ∀ b ∈ s.blockers, Needed s r b →
    ∃ l ∈ a.loans, l.holder = r.holder ∧
      ∃ p ∈ l.parents, MatchesKey p.key b ∧ RestrictionCovers w a p.key b)

/-- A whole-owner reference with a source-qualified parent: the weak relation
    imposes no obligation through the `whole` witness, while the cell-wise
    relation exposes the missing ancestry at `leftCell`. The witness is
    otherwise a genuine representation (feasible, well-shaped, ghost
    well-formed, source-complete, restriction-complete), so the cell-wise
    permission field alone separates the two specifications. -/
theorem weak_representation_counterexample :
    WeakPermissions pairWorld weakState sigmaWeak ∧
    RepresentsExceptPermissions weakContext pairWorld weakState sigmaWeak ∧
    ¬ Represents weakContext pairWorld weakState sigmaWeak := by
  have rows : weakState.loans =
      [row h false [whole, first] [{ key := liveKey p, definite := true, only := [first] }],
       row p false [first] []] := by decide +kernel
  refine ⟨?_, ⟨by decide +kernel, by decide +kernel, ghostB_sound (by decide +kernel), ?_, ?_⟩, ?_⟩
  · intro r hr l hl lh
    rw [rows] at hl
    simp only [sigmaWeak, List.mem_cons, List.mem_singleton, List.not_mem_nil, or_false] at hr hl
    rcases hr with rfl | rfl <;> rcases hl with rfl | rfl
    · refine ⟨whole, by decide +kernel, matchesB_sound (by decide +kernel), ?_⟩
      intro q hq cov
      simp only [row, List.mem_singleton] at hq
      subst hq
      exact absurd cov (by decide +kernel)
    · exact absurd lh (by decide)
    · exact absurd lh (by decide)
    · refine ⟨first, by decide +kernel, matchesB_sound (by decide +kernel), ?_⟩
      intro q hq
      simp [row] at hq
  · intro r hr
    rw [rows]
    simp only [sigmaWeak, List.mem_cons, List.mem_singleton, List.not_mem_nil, or_false] at hr
    rcases hr with rfl | rfl
    · exact ⟨row h false [whole, first] [{ key := liveKey p, definite := true, only := [first] }],
        by decide +kernel, rfl, rfl, whole, by decide +kernel, matchesB_sound (by decide +kernel)⟩
    · exact ⟨row p false [first] [], by decide +kernel, rfl, rfl, first, by decide +kernel,
        matchesB_sound (by decide +kernel)⟩
  · intro r _ b _ need
    simp [Needed, sigmaWeak] at need
  · intro rep
    have hl : row h false [whole, first]
        [{ key := liveKey p, definite := true, only := [first] }] ∈ weakState.loans := by
      decide +kernel
    have ancestry := rep.permissions (concrete h 2 rootCell false) (by decide +kernel) _ hl rfl
      { key := liveKey p, definite := true, only := [first] } (by decide +kernel) leftCell
      ⟨by decide +kernel, rfl, trivial⟩
      ⟨rfl, Or.inr ⟨first, by decide +kernel, by decide +kernel, rfl, rfl, trivial⟩⟩
      (liveBlocker p 1 [leftCell] false) (by decide +kernel) rfl
    exact no_ancestor_of_no_edge (fun _ m => by simp [sigmaWeak] at m) ancestry

end Vva.AncestryJoin
