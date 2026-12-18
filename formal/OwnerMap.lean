import Bundle

/-!
A complete type and function map for one measured unit split.
Index spaces are independent. A missing function translation is a failed
lookup, even if the client omitted the corresponding destructor as well.
-/
namespace Vva.UnitEffects.OwnerMap

abbrev Pairs := List (Nat × Nat)

structure Table where
  types : List String
  destructors : Pairs
  bodies : List (List String)
  deriving DecidableEq

structure Mapping where
  types : Pairs
  functions : Pairs
  deriving DecidableEq

def readPair (tag row : String) : Option (Nat × Nat) := do
  let [kind, i, j] := Input.words row | none
  guard (kind == tag)
  return (← Input.decimal i.toList, ← Input.decimal j.toList)

/-- Keep the destructor section separate from the ordinary function reader.
Only this simple, unsealed type grammar occurs in the measured programs. -/
def readTable (rows : List String) : Option Table := do
  let version :: source :: rest := rows | none
  guard (source == "source \"drop_contract.vva\"")
  let (types, rest) := rest.span fun s => (Input.words s).head? == some "type"
  let (drops, rest) := rest.span fun s => (Input.words s).head? == some "destructor"
  let ds ← drops.mapM (readPair "destructor")
  let t ← Bundle.parse (version :: source :: (types ++ rest))
  guard (t.types == types && t.members.isEmpty)
  return ⟨types, ds, t.bodies⟩

def symbol (body : List String) : Option String := do
  let ["fn ", name, " 1 0"] := Input.splitChar '"' (← body.head?) | none
  return name

/-- In this split every local function is published. The public order
comes from the projected function table, including the re-export. -/
def projection (src dst : Table) (types : Pairs) : Option Mapping := do
  let published ← dst.bodies.mapM symbol
  let names ← src.bodies.mapM symbol
  guard (decide published.Nodup && published.length == names.length)
  let functions ← names.zipIdx.mapM fun (name, i) => do
    let j := published.idxOf name
    guard (j < published.length)
    return (i, j)
  return ⟨types, functions⟩

def Table.Valid (t : Table) :=
  (t.destructors.map Prod.fst).Nodup ∧
  ∀ d ∈ t.destructors, d.1 < t.types.length ∧ d.2 < t.bodies.length

-- This fixture maps the whole source, while the destination may have
-- additional definitions. General unit imports may be selective.
def Total (pairs : Pairs) (src dst : Nat) :=
  pairs.length = src ∧ (pairs.map Prod.fst).Nodup ∧ (pairs.map Prod.snd).Nodup ∧
  ∀ p ∈ pairs, p.1 < src ∧ p.2 < dst

def Mapping.Valid (m : Mapping) (src dst : Table) :=
  src.Valid ∧ dst.Valid ∧ Total m.types src.types.length dst.types.length ∧
  Total m.functions src.bodies.length dst.bodies.length

/-- What production asks of an import map: in range and injective both
ways. It may leave source types and functions unmapped. -/
def Selective (pairs : Pairs) (src dst : Nat) :=
  (pairs.map Prod.fst).Nodup ∧ (pairs.map Prod.snd).Nodup ∧
  ∀ p ∈ pairs, p.1 < src ∧ p.2 < dst

def Mapping.Selective (m : Mapping) (src dst : Table) :=
  src.Valid ∧ dst.Valid ∧ OwnerMap.Selective m.types src.types.length dst.types.length ∧
  OwnerMap.Selective m.functions src.bodies.length dst.bodies.length

/-- Outer none means translation failed. Inner none is a real promise
that this type has no registered destructor. -/
def expected (src : Table) (m : Mapping) (i : Nat) : Option (Option Nat) :=
  match src.destructors.lookup i with
  | none => some none
  | some f => (m.functions.lookup f).map some

def Preserved (src dst : Table) (m : Mapping) :=
  m.Valid src dst ∧
  ∀ p ∈ m.types, expected src m p.1 = some (dst.destructors.lookup p.2)

instance (src dst : Table) (m : Mapping) : Decidable (Preserved src dst m) := by
  unfold Preserved Mapping.Valid Table.Valid Total
  infer_instance

instance (src dst : Table) (m : Mapping) : Decidable (m.Selective src dst) := by
  unfold Mapping.Selective Table.Valid Selective
  infer_instance

variable {src dst : Table} {m : Mapping} {i j f : Nat}

theorem Preserved.registered (h : Preserved src dst m) (mapped : (i, j) ∈ m.types)
    (registered : src.destructors.lookup i = some f) :
    ∃ g, m.functions.lookup f = some g ∧ dst.destructors.lookup j = some g := by
  have eq := h.2 (i, j) mapped
  change expected src m i = some (dst.destructors.lookup j) at eq
  unfold expected at eq
  simp only [registered] at eq
  cases found : m.functions.lookup f with
  | none => rw [found] at eq; contradiction
  | some g =>
    rw [found] at eq
    exact ⟨g, rfl, (Option.some.inj eq).symm⟩

theorem Preserved.absent (h : Preserved src dst m) (mapped : (i, j) ∈ m.types)
    (absent : src.destructors.lookup i = none) : dst.destructors.lookup j = none := by
  have eq := h.2 (i, j) mapped
  change expected src m i = some (dst.destructors.lookup j) at eq
  unfold expected at eq
  rw [absent] at eq
  exact (Option.some.inj eq).symm

/-- The three reasons the import loop reports for destructors. -/
inductive Refusal where
  | untranslated
  | conflicting
  | changed
  deriving DecidableEq

/-- One mapped type pair of one import, in production order: imports as
supplied, then each import's type pairs as listed. -/
structure Site where
  table : Table
  map : Mapping
  source : Nat
  target : Nat

def sites (imports : List (Table × Mapping)) : List Site :=
  imports.flatMap fun im => im.2.types.map fun p => ⟨im.1, im.2, p.1, p.2⟩

/-- The registration each reached destination type must carry. -/
abbrev Claims := List (Nat × Option Nat)

/-- The first import to reach a destination type fixes its claim, including
the promise of no destructor. A later import must repeat it exactly. -/
def claim (acc : Claims) (s : Site) : Refusal ⊕ Claims :=
  match expected s.table s.map s.source with
  | none => .inl .untranslated
  | some e =>
    match acc.lookup s.target with
    | none => .inr ((s.target, e) :: acc)
    | some prior => if prior = e then .inr acc else .inl .conflicting

def collect : List Site → Claims → Refusal ⊕ Claims
  | [], acc => .inr acc
  | s :: rest, acc =>
    match claim acc s with
    | .inr next => collect rest next
    | .inl r => .inl r

/-- Only after every import has been read are the claims compared with the
candidate, so the first two reasons do not depend on its registrations. -/
def verdict (imports : List (Table × Mapping)) (dst : Table) : Option Refusal :=
  match collect (sites imports) [] with
  | .inl r => some r
  | .inr acc => if acc.all fun c => dst.destructors.lookup c.1 == c.2 then none else some .changed

private theorem mem_of_lookup {acc : Claims} {t : Nat} {e : Option Nat}
    (h : acc.lookup t = some e) : (t, e) ∈ acc := by
  induction acc with
  | nil => contradiction
  | cons c cs ih =>
    obtain ⟨a, b⟩ := c
    rw [List.lookup_cons] at h
    cases eq : t == a with
    | true =>
      rw [eq] at h
      obtain rfl : t = a := beq_iff_eq.mp eq
      obtain rfl : b = e := Option.some.inj h
      exact List.mem_cons_self
    | false =>
      rw [eq] at h
      exact List.mem_cons_of_mem _ (ih h)

private def Met (dst : Table) (s : Site) :=
  expected s.table s.map s.source = some (dst.destructors.lookup s.target)
private def Agrees (dst : Table) (acc : Claims) := ∀ c ∈ acc, dst.destructors.lookup c.1 = c.2

/-- Successful reading keeps earlier claims and records every site's own. -/
private theorem collected {ss : List Site} {acc out : Claims} (ok : collect ss acc = .inr out) :
    (∀ t e, acc.lookup t = some e → out.lookup t = some e) ∧
    ∀ s ∈ ss, ∃ e,
      expected s.table s.map s.source = some e ∧ out.lookup s.target = some e := by
  induction ss generalizing acc with
  | nil =>
    obtain rfl : acc = out := Sum.inr.inj ok
    exact ⟨fun _ _ h => h, fun _ h => nomatch h⟩
  | cons s rest ih =>
    unfold collect at ok
    cases step : claim acc s with
    | inl r => rw [step] at ok; contradiction
    | inr next =>
      rw [step] at ok
      obtain ⟨keep, all⟩ := ih ok
      unfold claim at step
      cases want : expected s.table s.map s.source with
      | none => rw [want] at step; contradiction
      | some e =>
        rw [want] at step
        cases seen : acc.lookup s.target with
        | none =>
          rw [seen] at step
          obtain rfl : (s.target, e) :: acc = next := Sum.inr.inj step
          have here : ((s.target, e) :: acc).lookup s.target = some e := by
            rw [List.lookup_cons, beq_self_eq_true]
          refine ⟨fun t e' h => keep t e' ?_, ?_⟩
          · rw [List.lookup_cons]
            cases eq : t == s.target with
            | true => rw [beq_iff_eq.mp eq, seen] at h; contradiction
            | false => exact h
          · intro x member
            cases member with
            | head => exact ⟨e, want, keep _ _ here⟩
            | tail _ later => exact all x later
        | some prior =>
          rw [seen] at step
          dsimp only at step
          by_cases same : prior = e
          · rw [if_pos same] at step
            obtain rfl : acc = next := Sum.inr.inj step
            refine ⟨keep, ?_⟩
            intro x member
            cases member with
            | head => exact ⟨e, want, keep _ _ (same ▸ seen)⟩
            | tail _ later => exact all x later
          · rw [if_neg same] at step; contradiction

/-- Claims that already agree with the candidate never conflict. -/
private theorem collects {dst : Table} {ss : List Site} {acc : Claims} (agrees : Agrees dst acc)
    (met : ∀ s ∈ ss, Met dst s) : ∃ out, collect ss acc = .inr out ∧ Agrees dst out := by
  induction ss generalizing acc with
  | nil => exact ⟨acc, rfl, agrees⟩
  | cons s rest ih =>
    have want : expected s.table s.map s.source = some (dst.destructors.lookup s.target) :=
      met s List.mem_cons_self
    have later := fun x h => met x (List.mem_cons_of_mem _ h)
    unfold collect claim
    rw [want]
    cases seen : acc.lookup s.target with
    | none =>
      apply ih _ later
      intro c member
      cases member with
      | head => rfl
      | tail _ old => exact agrees c old
    | some prior =>
      have same : prior = dst.destructors.lookup s.target := (agrees _ (mem_of_lookup seen)).symm
      simp only [if_pos same]
      exact ih agrees later

/-- The ordered reading admits a candidate exactly when every import's
obligation holds. Order selects only the reported reason. -/
theorem verdict_none {imports : List (Table × Mapping)} {dst : Table} :
    verdict imports dst = none ↔ ∀ im ∈ imports, ∀ p ∈ im.2.types,
      expected im.1 im.2 p.1 = some (dst.destructors.lookup p.2) := by
  have member : (∀ s ∈ sites imports, Met dst s) ↔ ∀ im ∈ imports, ∀ p ∈ im.2.types,
      expected im.1 im.2 p.1 = some (dst.destructors.lookup p.2) := by
    constructor
    · intro h im hi p hp
      exact h ⟨im.1, im.2, p.1, p.2⟩
        (List.mem_flatMap.mpr ⟨im, hi, List.mem_map.mpr ⟨p, hp, rfl⟩⟩)
    · intro h s hs
      obtain ⟨im, hi, inside⟩ := List.mem_flatMap.mp hs
      obtain ⟨p, hp, rfl⟩ := List.mem_map.mp inside
      exact h im hi p hp
  rw [← member]
  unfold verdict
  constructor
  · intro h s hs
    cases ok : collect (sites imports) [] with
    | inl r => rw [ok] at h; contradiction
    | inr acc =>
      rw [ok] at h
      obtain ⟨e, want, found⟩ := (collected ok).2 s hs
      have every : acc.all (fun c => dst.destructors.lookup c.1 == c.2) = true := by
        dsimp only at h
        cases all : acc.all (fun c => dst.destructors.lookup c.1 == c.2) with
        | true => rfl
        | false => rw [all] at h; contradiction
      have kept := List.all_eq_true.mp every _ (mem_of_lookup found)
      exact want.trans (congrArg some (beq_iff_eq.mp kept).symm)
  · intro h
    obtain ⟨out, ok, agrees⟩ := collects (dst := dst) (acc := []) (fun _ h => nomatch h) h
    rw [ok]
    have every : out.all (fun c => dst.destructors.lookup c.1 == c.2) = true :=
      List.all_eq_true.mpr fun c hc => beq_iff_eq.mpr (agrees c hc)
    simp only [every, if_true]

/-- For one valid mapped interface this is the obligation stated above. -/
theorem preserved_iff :
    Preserved src dst m ↔ m.Valid src dst ∧ verdict [(src, m)] dst = none := by
  rw [verdict_none]
  exact and_congr_right fun _ =>
    ⟨fun h im hi => by rw [List.mem_singleton.mp hi]; exact h,
     fun h => h (src, m) List.mem_cons_self⟩

end Vva.UnitEffects.OwnerMap
