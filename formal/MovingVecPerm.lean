import MovingVec

/-! P9-style permission admission is independent of the raw memory.
    One vector owns a prefix of non-Copy handles; an external supply owns
    the arguments waiting to be consumed. A destructor consumes a handle
    and appends its identity to the chronological drop trace. -/
namespace MovingVec

structure Loan where
  serial : Nat
  ptr : Addr
  index : Nat
  deriving DecidableEq, Repr

structure Ghost where
  owner : Option Addr
  cells : List Elem
  pending : List Elem
  dropped : List Elem
  loan : Option Loan
  nextLoan : Nat
  deriving DecidableEq, Repr

def Ghost.inventory (g : Ghost) : List Elem := g.cells ++ g.pending ++ g.dropped

structure State where
  raw : Mem
  ghost : Ghost
  deriving DecidableEq, Repr

structure Valid (s : State) : Prop where
  backing : Input s.raw s.ghost.owner s.ghost.cells
  unique : s.ghost.inventory.Nodup
  loans : ∀ l, s.ghost.loan = some l →
    s.ghost.owner = some l.ptr ∧ l.index < s.ghost.cells.length ∧ l.serial < s.ghost.nextLoan

/-- Borrow IDs are not addresses. The serial is never reused within this
    vector's lifetime, including when borrowing the same index again. -/
def Ghost.issue (g : Ghost) (p : Addr) (i : Nat) : Loan := ⟨g.nextLoan, p, i⟩

inductive Cmd where
  | read (p : Addr) (i : Nat)
  | borrow (p : Addr) (i : Nat)
  | readLoan (l : Loan)
  | endLoan (l : Loan)
  | reserve (p : Addr) (bytes : Nat) (choice : Choice)
  | push (p : Addr) (choice : Choice) (laterAllocationSucceeds : Bool)
  | popDrop (p : Addr)
  | destroy (p : Addr)
  deriving DecidableEq, Repr

def Exclusive (g : Ghost) (p : Addr) : Prop := g.owner = some p ∧ g.loan = none

instance (g : Ghost) (p : Addr) : Decidable (Exclusive g p) := inferInstanceAs (Decidable (_ ∧ _))

/-- Ghost-only check. A live shared loan blocks *every* exclusive vector
    operation, including a no-op reserve or a failed allocation attempt. -/
def Allowed (g : Ghost) : Cmd → Prop
  | .read p i => g.owner = some p ∧ i < g.cells.length
  | .borrow p i => g.owner = some p ∧ i < g.cells.length ∧ g.loan = none
  | .readLoan l | .endLoan l => g.loan = some l
  | .reserve p _ _ | .destroy p => Exclusive g p
  | .push p _ _ => Exclusive g p ∧ g.pending ≠ []
  | .popDrop p => Exclusive g p ∧ g.cells ≠ []

instance (g : Ghost) (cmd : Cmd) : Decidable (Allowed g cmd) := by
  cases cmd <;> unfold Allowed <;> infer_instance

inductive Event where
  | read (id : Elem) -- observation, not another owned element
  | borrowed (loan : Loan)
  | ended (loan : Loan)
  | reserved (success : Bool)
  | pushed (id : Elem)
  | failedBeforeMove (droppedInput : Elem)
  | failedAfterReserve (droppedInput : Elem)
  | poppedAndDropped (id : Elem)
  | destroyed (ids : List Elem)
  deriving DecidableEq, Repr

def Event.drops : Event → List Elem
  | .failedBeforeMove x | .failedAfterReserve x | .poppedAndDropped x => [x]
  | .destroyed xs => xs
  | _ => []

def reserve (s : State) (p : Addr) (bytes : Nat) (choice : Choice) :
    Option (State × Bool) := do
  match ← reallocate .good s.raw (some p) bytes choice with
  | .refused m => pure ({s with raw := m}, false)
  | .returned m q => pure (⟨m, {s.ghost with owner := some q}⟩, true)

/-- A view of the raw contract at the vector boundary. The success alternative
    witnesses actual storage and its extent; it does not use the advertised
    length as evidence for capacity. -/
inductive ReserveSpec (s : State) (bytes : Nat) : State → Bool → Prop
  | refused : ReserveSpec s bytes s false
  | returned (m : Mem) (q : Addr) (b : Block)
      (hb : m.get q = some b) (hc : bytes ≤ b.capacity)
      (he : b.cells = s.ghost.cells) (hw : b.sized) (hf : Fresh m)
      (retired : ∀ old, s.ghost.owner = some old → old ≠ q → m.get old = none)
      (frame : ∀ a, a ≠ q → s.ghost.owner ≠ some a → m.get a = s.raw.get a)
      (newId : s.ghost.owner ≠ some q → s.raw.next ≤ q ∧ s.raw.get q = none) :
      ReserveSpec s bytes ⟨m, {s.ghost with owner := some q}⟩ true

theorem reserve_sound {s : State} {p : Addr} (h : Valid s)
    (ho : s.ghost.owner = some p) (bytes : Nat) (choice : Choice) :
    ∃ t ok, reserve s p bytes choice = some (t, ok) ∧ ReserveSpec s bytes t ok := by
  have hi := h.backing
  rw [ho] at hi
  obtain ⟨out, hout, hs⟩ := good_reallocate hi bytes choice
  cases out with
  | refused m =>
    change m = s.raw at hs
    subst m
    exact ⟨s, false, by simp [reserve, hout], .refused⟩
  | returned m q =>
    obtain ⟨⟨b, hb, hc, he, hw⟩, hretired, hframe, hnew, hf⟩ := hs
    exact ⟨_, true, by simp [reserve, hout], .returned m q b hb hc he hw hf (by simpa [ho] using hretired) (by simpa [ho] using hframe) (by simpa [ho] using hnew)⟩

theorem reserve_preserves {s t : State} {bytes : Nat} {ok : Bool}
    (h : Valid s) (hl : s.ghost.loan = none) (hs : ReserveSpec s bytes t ok) :
    Valid t ∧ s.ghost.inventory = t.ghost.inventory ∧ t.ghost.dropped = s.ghost.dropped := by
  cases hs with
  | refused => exact ⟨h, rfl, rfl⟩
  | returned m q b hb hc he hw hf hretired hframe hnew =>
    refine ⟨⟨⟨hf, b, hb, he, hw⟩, h.unique, ?_⟩, rfl, rfl⟩
    intro l hloan
    simp [hl] at hloan

def rawAppend (m : Mem) (p : Addr) (i : Nat) (x : Elem) : Option Mem := do
  let b ← m.get p
  if i = b.cells.length ∧ (i + 1) * stride ≤ b.capacity then
    pure (m.put p (some {b with cells := b.cells ++ [x]}))
  else none

def splitLast (xs : List Elem) : Option (List Elem × Elem) :=
  match xs.reverse with
  | [] => none
  | x :: rest => some (rest.reverse, x)

theorem splitLast_spec {xs : List Elem} (hne : xs ≠ []) :
    ∃ ys x, splitLast xs = some (ys, x) ∧ xs = ys ++ [x] := by
  cases h : xs.reverse with
  | nil =>
    have hh := congrArg List.reverse h
    simp at hh
    contradiction
  | cons x rest =>
    exact ⟨rest.reverse, x, by simp [splitLast, h], by
      have hh := congrArg List.reverse h
      simpa using hh⟩

def rawPop (m : Mem) (p : Addr) : Option (Mem × Elem) := do
  let b ← m.get p
  let (ys, x) ← splitLast b.cells
  pure (m.put p (some {b with cells := ys}), x)

def dropInput (s : State) (x : Elem) (rest : List Elem) : State :=
  {s with ghost := {s.ghost with pending := rest, dropped := s.ghost.dropped ++ [x]}}

def appendInput (s : State) (x : Elem) (rest : List Elem) : Option State := do
  let p ← s.ghost.owner
  let m ← rawAppend s.raw p s.ghost.cells.length x
  pure ⟨m, {s.ghost with cells := s.ghost.cells ++ [x], pending := rest}⟩

/-- A hypothetical fallible push wrapper (NOT today's raw_fail semantics).
    The caller transfers one existing non-Copy argument. If reserve refuses,
    it is dropped while the old backing is still owned. If a subsequent
    allocation refuses after reserve, the new backing is retained and only
    the input is dropped. No rollback to the retired block is attempted. -/
def push (s : State) (p : Addr) (choice : Choice) (laterSucceeds : Bool) :
    Option (State × Event) := do
  let x :: rest := s.ghost.pending | none
  let (t, ok) ← reserve s p ((s.ghost.cells.length + 1) * stride) choice
  if !ok then pure (dropInput t x rest, .failedBeforeMove x)
  else if !laterSucceeds then pure (dropInput t x rest, .failedAfterReserve x)
  else
    let t' ← appendInput t x rest
    pure (t', .pushed x)

def execute (s : State) : Cmd → Option (State × Event)
  | .read p i => do
    let x ← rawRead s.raw p i
    pure (s, .read x)
  | .borrow p i =>
    let l := s.ghost.issue p i
    some (⟨s.raw, {s.ghost with loan := some l, nextLoan := s.ghost.nextLoan + 1}⟩,
      .borrowed l)
  | .readLoan l => do
    let x ← rawRead s.raw l.ptr l.index
    pure (s, .read x)
  | .endLoan l =>
    some (⟨s.raw, {s.ghost with loan := none}⟩, .ended l)
  | .reserve p bytes choice => do
    let (t, ok) ← reserve s p bytes choice
    pure (t, .reserved ok)
  | .push p c a => push s p c a
  | .popDrop p => do
    let (m, x) ← rawPop s.raw p
    pure (⟨m, {s.ghost with cells := s.ghost.cells.dropLast, dropped := s.ghost.dropped ++ [x]}⟩, .poppedAndDropped x)
  | .destroy p => do
    let b ← s.raw.get p
    let m ← rawFree s.raw p
    pure (⟨m, {s.ghost with owner := none, cells := [], dropped := s.ghost.dropped ++ b.cells}⟩, .destroyed b.cells)

/-- Concrete admission for examples. It uses only ghost ownership at each
    instruction. The raw evaluator can fault independently of the check. -/
def checkedStep (s : State) (cmd : Cmd) : Option (State × Event) :=
  if Allowed s.ghost cmd then execute s cmd else none

theorem move_to_end (x : Elem) (xs : List Elem) : (x :: xs).Perm (xs ++ [x]) := by
  simpa using (List.perm_append_comm (l₁ := [x]) (l₂ := xs))

theorem drop_input_inventory {s : State} {x : Elem} {rest : List Elem}
    (hp : s.ghost.pending = x :: rest) :
    s.ghost.inventory.Perm (dropInput s x rest).ghost.inventory := by
  simp only [Ghost.inventory, dropInput, hp, List.append_assoc, List.cons_append]
  simpa [List.append_assoc] using (move_to_end x (rest ++ s.ghost.dropped)).append_left s.ghost.cells

theorem drop_input_safe {s : State} {x : Elem} {rest : List Elem}
    (hv : Valid s) (hp : s.ghost.pending = x :: rest) :
    Valid (dropInput s x rest) ∧
    s.ghost.inventory.Perm (dropInput s x rest).ghost.inventory := by
  have hperm := drop_input_inventory hp
  exact ⟨⟨hv.backing, hperm.nodup_iff.mp hv.unique, hv.loans⟩, hperm⟩

theorem append_safe {s : State} {p : Addr} {b : Block} {x : Elem} {rest : List Elem}
    (hv : Valid s) (ho : s.ghost.owner = some p) (hl : s.ghost.loan = none)
    (hb : s.raw.get p = some b) (he : b.cells = s.ghost.cells)
    (hc : (s.ghost.cells.length + 1) * stride ≤ b.capacity)
    (hp : s.ghost.pending = x :: rest) :
    ∃ t, appendInput s x rest = some t ∧ Valid t ∧
      s.ghost.inventory = t.ghost.inventory ∧
      t.ghost.cells = s.ghost.cells ++ [x] ∧ t.ghost.dropped = s.ghost.dropped ∧ t.ghost.pending = rest := by
  let b' : Block := {b with cells := b.cells ++ [x]}
  let t : State := ⟨s.raw.put p (some b'),
    {s.ghost with cells := s.ghost.cells ++ [x], pending := rest}⟩
  have hf := hv.backing.1
  have hsz : b'.sized := by simpa [b', Block.sized, he] using hc
  have hperm : s.ghost.inventory = t.ghost.inventory := by
    simp [t, Ghost.inventory, hp, List.append_assoc]
  refine ⟨t, by simp [appendInput, rawAppend, ho, hb, he, hc, t, b'], ?_,
    hperm, rfl, rfl, rfl⟩
  refine ⟨⟨fresh_put hf (live_below hf hb) _, ?_⟩, ?_, ?_⟩
  · change (match s.ghost.owner with | none => _ | some p => _)
    rw [ho]
    exact ⟨b', get_put_same _ _ _, by simp [b', he, t], hsz⟩
  · rw [← hperm]; exact hv.unique
  · intro l hloan
    simp [t, hl] at hloan

/-- Strong push contract including all failure choices: input consumed once,
    old ordered prefix preserved on either failure, no old element destroyed,
    no argument destructor on successful append. The independent allocator
    theorem supplies the actual extent for the raw write. -/
theorem push_safe {s : State} {p : Addr} {x : Elem} {rest : List Elem}
    (hv : Valid s) (ho : s.ghost.owner = some p) (hl : s.ghost.loan = none)
    (hp : s.ghost.pending = x :: rest) (choice : Choice) (later : Bool) :
    ∃ t ev, push s p choice later = some (t, ev) ∧ Valid t ∧
      s.ghost.inventory.Perm t.ghost.inventory ∧ t.ghost.pending = rest ∧
      (ev = .pushed x ∧ t.ghost.cells = s.ghost.cells ++ [x] ∧
        t.ghost.dropped = s.ghost.dropped ∨
      t.ghost.cells = s.ghost.cells ∧ t.ghost.dropped = s.ghost.dropped ++ [x] ∧
        (ev = .failedBeforeMove x ∧ t = dropInput s x rest ∨
          ev = .failedAfterReserve x ∧ ∃ r,
            reserve s p ((s.ghost.cells.length + 1) * stride) choice = some (r, true) ∧
            ReserveSpec s ((s.ghost.cells.length + 1) * stride) r true ∧
            t = dropInput r x rest)) := by
  obtain ⟨t, ok, hr, hs⟩ := reserve_sound hv ho ((s.ghost.cells.length + 1) * stride) choice
  have ⟨ht, hperm, _⟩ := reserve_preserves hv hl hs
  cases hs with
  | refused =>
    have ⟨hvalid, hdrop⟩ := drop_input_safe hv hp
    exact ⟨_, _, by simp [push, hp, hr], hvalid, hdrop, rfl, Or.inr ⟨rfl, rfl, Or.inl ⟨rfl, rfl⟩⟩⟩
  | returned m q b hb hc he hw hf hretired hframe hnew =>
    by_cases hlate : later = true
    · have hpn : (Ghost.pending ({s.ghost with owner := some q} : Ghost)) = x :: rest := hp
      obtain ⟨u, hu, hvalid, hinv, hcells, hdrops, hpending⟩ :=
        append_safe (s := ⟨m, {s.ghost with owner := some q}⟩) ht rfl hl hb he hc hpn
      refine ⟨u, .pushed x, ?_, hvalid, ?_, hpending, Or.inl ⟨rfl, hcells, hdrops⟩⟩
      · unfold push
        rw [hp]
        simp [hr, hlate, hu]
      · rw [hperm, hinv]
    · have hfalse : later = false := by cases later <;> simp_all
      have ⟨hvalid, hdrop⟩ := drop_input_safe ht (show s.ghost.pending = x :: rest from hp)
      refine ⟨_, _, by simp [push, hp, hr, hfalse], hvalid, ?_, rfl,
        Or.inr ⟨rfl, rfl, Or.inr ⟨rfl, _, hr, .returned m q b hb hc he hw hf hretired hframe hnew, rfl⟩⟩⟩
      rw [hperm]; exact hdrop

theorem read_safe {s : State} {p : Addr} {i : Nat} (hv : Valid s)
    (ho : s.ghost.owner = some p) (hi : i < s.ghost.cells.length) :
    ∃ x, rawRead s.raw p i = some x ∧ s.ghost.cells[i]? = some x := by
  have hb := hv.backing.2
  rw [ho] at hb
  obtain ⟨b, hget, he, hsz⟩ := hb
  have hbound : (i + 1) * stride ≤ b.capacity := by
    unfold Block.sized at hsz
    rw [he] at hsz
    exact Nat.le_trans (Nat.mul_le_mul_right _ (Nat.succ_le_of_lt hi)) hsz
  exact ⟨s.ghost.cells[i], by simp [rawRead, hget, hbound, he], by simp⟩

theorem pop_safe {s : State} {p : Addr} (hv : Valid s)
    (ho : s.ghost.owner = some p) (hl : s.ghost.loan = none) (hn : s.ghost.cells ≠ []) :
    ∃ t x, execute s (.popDrop p) = some (t, .poppedAndDropped x) ∧
      Valid t ∧ s.ghost.inventory.Perm t.ghost.inventory ∧
      s.ghost.cells = t.ghost.cells ++ [x] ∧ t.ghost.dropped = s.ghost.dropped ++ [x] := by
  have hb := hv.backing.2
  rw [ho] at hb
  obtain ⟨b, hget, he, hsz⟩ := hb
  obtain ⟨ys, x, hsplit, heq⟩ := splitLast_spec hn
  have hlast : s.ghost.cells.dropLast = ys := by simp [heq]
  let b' : Block := {b with cells := ys}
  let t : State := ⟨s.raw.put p (some b'), {s.ghost with cells := ys, dropped := s.ghost.dropped ++ [x]}⟩
  have hw : b'.sized := by
    unfold Block.sized at *
    simp only [b', he, heq, List.length_append, List.length_singleton] at hsz ⊢
    exact Nat.le_trans (Nat.mul_le_mul_right _ (Nat.le_succ _)) hsz
  have hperm : s.ghost.inventory.Perm t.ghost.inventory := by
    simp [Ghost.inventory, t, heq, List.append_assoc]
    simpa [List.append_assoc] using
      (move_to_end x (s.ghost.pending ++ s.ghost.dropped)).append_left ys
  refine ⟨t, x, by simp [execute, rawPop, hget, he, hsplit, hlast, t, b'], ?_, hperm, heq, rfl⟩
  refine ⟨⟨fresh_put hv.backing.1 (live_below hv.backing.1 hget) _, ?_⟩,
    hperm.nodup_iff.mp hv.unique, ?_⟩
  · change (match s.ghost.owner with | none => ys = [] | some p => _)
    rw [ho]
    exact ⟨b', get_put_same _ _ _, rfl, hw⟩
  · intro l hloan; simp [t, hl] at hloan

theorem destroy_safe {s : State} {p : Addr} (hv : Valid s)
    (ho : s.ghost.owner = some p) (hl : s.ghost.loan = none) :
    ∃ t, execute s (.destroy p) = some (t, .destroyed s.ghost.cells) ∧
      Valid t ∧ s.ghost.inventory.Perm t.ghost.inventory ∧
      t.ghost.owner = none ∧ t.raw.get p = none ∧
      t.ghost.dropped = s.ghost.dropped ++ s.ghost.cells := by
  have hb := hv.backing.2
  rw [ho] at hb
  obtain ⟨b, hget, he, _⟩ := hb
  let t : State := ⟨s.raw.put p none, {s.ghost with owner := none, cells := [], dropped := s.ghost.dropped ++ s.ghost.cells}⟩
  have hperm : s.ghost.inventory.Perm t.ghost.inventory := by
    simpa [Ghost.inventory, t, List.append_assoc] using
      (List.perm_append_comm (l₁ := s.ghost.cells) (l₂ := s.ghost.pending ++ s.ghost.dropped))
  refine ⟨t, by simp [execute, rawFree, hget, he, t], ?_, hperm, rfl, get_put_same _ _ _, rfl⟩
  refine ⟨⟨fresh_put hv.backing.1 (live_below hv.backing.1 hget) _, rfl⟩,
    hperm.nodup_iff.mp hv.unique, ?_⟩
  intro l hloan; simp [t, hl] at hloan

/-- The raw copy creates two representations, not two permission tokens.
    The destination is staging storage: even though a physical read can
    succeed there, the ghost checker cannot admit it as a vector access. -/
theorem staging_not_owned {s : State} {p : Addr} {old : Block} {cap : Nat}
    (hv : Valid s) (ho : s.ghost.owner = some p) (hb : s.raw.get p = some old)
    (hc : old.capacity ≤ cap) :
    let m := (s.raw.alloc ⟨cap, []⟩).put s.raw.next (some ⟨cap, old.cells⟩)
    rawCopy .good (s.raw.alloc ⟨cap, []⟩) p s.raw.next old.capacity = some m ∧
    Valid ⟨m, s.ghost⟩ ∧ (∀ i, ¬ Allowed s.ghost (.read s.raw.next i)) ∧
      ¬ Allowed s.ghost (.destroy s.raw.next) := by
  have h := pooled_copy_stage hv.backing.1 hb hc
  have hp := live_below hv.backing.1 hb
  have hf := fresh_put (fresh_alloc s.raw hv.backing.1 ⟨cap, []⟩)
    (p := s.raw.next) (Nat.lt_succ_self _) (some ⟨cap, old.cells⟩)
  have hin := hv.backing.2
  rw [ho] at hin
  obtain ⟨b, hget, he, hw⟩ := hin
  have hbe : b = old := Option.some.inj (hget.symm.trans hb)
  subst b
  refine ⟨h.1, ⟨⟨hf, ?_⟩, hv.unique, hv.loans⟩, ?_, ?_⟩
  · change (match s.ghost.owner with | none => _ | some _ => _)
    rw [ho]
    exact ⟨old, h.2.1, he, hw⟩
  · intro i ha
    have heq : p = s.raw.next := Option.some.inj (ho.symm.trans ha.1)
    exact (Nat.ne_of_lt hp) heq
  · intro ha
    have heq : p = s.raw.next := Option.some.inj (ho.symm.trans ha.1)
    exact (Nat.ne_of_lt hp) heq

/-- Admission is independent of the raw execution. Every admitted primitive
    on a valid state completes without memory fault, retains the backing
    invariant, neither duplicates nor loses an owned element identity, and
    changes the drop trace by exactly its declared destructor events. -/
theorem permission_step {s : State} (hv : Valid s) (cmd : Cmd)
    (ha : Allowed s.ghost cmd) :
    ∃ t ev, checkedStep s cmd = some (t, ev) ∧ Valid t ∧
      s.ghost.inventory.Perm t.ghost.inventory ∧
      t.ghost.dropped = s.ghost.dropped ++ ev.drops := by
  have finish : ∀ t ev, execute s cmd = some (t, ev) → Valid t →
      s.ghost.inventory.Perm t.ghost.inventory →
      t.ghost.dropped = s.ghost.dropped ++ ev.drops →
      ∃ t ev, checkedStep s cmd = some (t, ev) ∧ Valid t ∧
        s.ghost.inventory.Perm t.ghost.inventory ∧
        t.ghost.dropped = s.ghost.dropped ++ ev.drops := by
    intro t ev h ht hp hd
    exact ⟨t, ev, by simp [checkedStep, ha, h], ht, hp, hd⟩
  cases cmd with
  | read p i =>
    obtain ⟨x, hx, _⟩ := read_safe hv ha.1 ha.2
    exact finish s (.read x) (by simp [execute, hx]) hv (List.Perm.refl _) (by simp [Event.drops])
  | readLoan l =>
    have ⟨ho, hi, _⟩ := hv.loans l ha
    obtain ⟨x, hx, _⟩ := read_safe hv ho hi
    exact finish s (.read x) (by simp [execute, hx]) hv (List.Perm.refl _) (by simp [Event.drops])
  | borrow p i =>
    let l := s.ghost.issue p i
    let t : State := ⟨s.raw, {s.ghost with loan := some l, nextLoan := s.ghost.nextLoan + 1}⟩
    apply finish t (.borrowed l) rfl
    · refine ⟨hv.backing, hv.unique, ?_⟩
      intro k hk
      have hkl : l = k := Option.some.inj hk
      subst k
      exact ⟨ha.1, ha.2.1, Nat.lt_succ_self _⟩
    · exact List.Perm.refl _
    · simp [t, Event.drops]
  | endLoan l =>
    let t : State := ⟨s.raw, {s.ghost with loan := none}⟩
    apply finish t (.ended l) rfl
    · refine ⟨hv.backing, hv.unique, ?_⟩
      intro k hk; contradiction
    · exact List.Perm.refl _
    · simp [t, Event.drops]
  | reserve p bytes c =>
    obtain ⟨t, ok, hr, hs⟩ := reserve_sound hv ha.1 bytes c
    obtain ⟨ht, hp, hd⟩ := reserve_preserves hv ha.2 hs
    apply finish t (.reserved ok) (by simp [execute, hr]) ht
    · rw [hp]
    · simpa [Event.drops] using hd
  | push p c a =>
    cases hp : s.ghost.pending with
    | nil => exact False.elim (ha.2 hp)
    | cons x rest =>
      obtain ⟨t, ev, hr, ht, hperm, _, hpost⟩ := push_safe hv ha.1.1 ha.1.2 hp c a
      apply finish t ev hr ht hperm
      rcases hpost with ⟨rfl, _, hd⟩ | ⟨_, hd, hcut⟩
      · simpa [Event.drops] using hd
      · rcases hcut with ⟨rfl, _⟩ | ⟨rfl, _⟩ <;> exact hd
  | popDrop p =>
    obtain ⟨t, x, hr, ht, hp, _, hd⟩ := pop_safe hv ha.1.1 ha.1.2 ha.2
    exact finish t (.poppedAndDropped x) hr ht hp hd
  | destroy p =>
    obtain ⟨t, hr, ht, hp, _, _, hd⟩ := destroy_safe hv ha.1 ha.2
    exact finish t (.destroyed s.ghost.cells) hr ht hp hd

/-- A trace certificate is a list of ghost-admitted, independently executed
    transitions. The local permission_step theorem establishes that the raw
    transition exists before this certificate needs to supply it. -/
inductive Admitted : State → List Cmd → State → List Event → Prop
  | nil (s) : Admitted s [] s []
  | cons {s t u cmd rest ev events} :
    Allowed s.ghost cmd → execute s cmd = some (t, ev) →
    Admitted t rest u events → Admitted s (cmd :: rest) u (ev :: events)

/-- A finite trace retains the unique inventory and the exact chronological
    destructor sequence. Together with Nodup this excludes a second drop
    of any identity; pending external owners may deliberately remain live. -/
theorem trace_preserves {s t : State} {cmds : List Cmd} {events : List Event}
    (hv : Valid s) (h : Admitted s cmds t events) :
    Valid t ∧ s.ghost.inventory.Perm t.ghost.inventory ∧
      t.ghost.dropped = s.ghost.dropped ++ events.flatMap Event.drops := by
  induction h with
  | nil => exact ⟨hv, List.Perm.refl _, by simp⟩
  | @cons s t u cmd rest ev events ha he ht ih =>
    obtain ⟨t', ev', hstep, hvalid, hperm, hdrop⟩ := permission_step hv cmd ha
    simp [checkedStep, ha, he] at hstep
    obtain ⟨rfl, rfl⟩ := hstep
    obtain ⟨hu, hpu, hdu⟩ := ih hvalid
    exact ⟨hu, hperm.trans hpu, by simp [hdu, hdrop, List.append_assoc]⟩

def run (s : State) : List Cmd → Option (State × List Event)
  | [] => some (s, [])
  | cmd :: rest => do
    let (t, ev) ← checkedStep s cmd
    let (u, events) ← run t rest
    pure (u, ev :: events)

theorem run_certificate {s t : State} {cmds : List Cmd} {events : List Event}
    (h : run s cmds = some (t, events)) : Admitted s cmds t events := by
  induction cmds generalizing s events with
  | nil =>
    simp [run] at h
    obtain ⟨rfl, rfl⟩ := h
    exact .nil _
  | cons cmd rest ih =>
    by_cases ha : Allowed s.ghost cmd
    · cases he : execute s cmd with
      | none => simp [run, checkedStep, ha, he] at h
      | some pair =>
        obtain ⟨mid, ev⟩ := pair
        cases hr : run mid rest with
        | none => simp [run, checkedStep, ha, he, hr] at h
        | some last =>
          obtain ⟨u, es⟩ := last
          simp [run, checkedStep, ha, he, hr] at h
          obtain ⟨rfl, rfl⟩ := h
          exact .cons ha he (ih hr)
    · simp [run, checkedStep, ha] at h

theorem run_preserves {s t : State} {cmds : List Cmd} {events : List Event}
    (hv : Valid s) (hr : run s cmds = some (t, events)) :
    Valid t ∧ s.ghost.inventory.Perm t.ghost.inventory ∧
      t.ghost.dropped = s.ghost.dropped ++ events.flatMap Event.drops :=
  trace_preserves hv (run_certificate hr)

end MovingVec
