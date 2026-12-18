import ReaderFraming
import InstructionSites
import CleanupInventory

/-!
Numeric functions, signatures, declared host ceilings, cleanup nodes,
construction witnesses and publications for the measured velvalia IR specimens.
The reader accepts one-parameter headers. The parameter is the first local
and the result type comes from the header. The t-index and
label encoding below is the fixture convention for L1's opaque signature.
It is local to this checked text, with no cross-unit type or ABI claim.
Compare the entire optional declaration before interpreting its effect
on a caller. Effective rows alone cannot recover whether a bound was written.

The runner assumes stable private copies, faithful quotation, hashing and
the stored checker. Authorization of the expected principal and digest is
external. No claim about general grammar, linking or execution follows.
-/
namespace Vva.UnitEffects.Scoped
open Coverage

structure Decl where
  index : Nat
  key : Id
  signature : String

-- Take only the first quoted label. The Handles row also quotes its fields.
def typeToken (types : List String) (i : Nat) : Option String := do
  let "type " :: name :: _ :: _ := Input.splitChar '"' (← types[i]?) | none
  return "t" ++ toString i ++ ":" ++ name

def signature (types : List String) (b : Block String) : Option String := do
  let p ← b.locals[0]?
  let param ← typeToken types p
  let result ← typeToken types b.result
  return "(" ++ param ++ ")->" ++ result

-- Check the sites of this very definition against the measured instructions.
private def definition (pin : UnitKey) (types names : List String) (b : Block String)
    (g : Graph) (n : Node) : Option (String × Option Row) :=
  match n.body with
  | .defined sig declared sites =>
    if Sites.check pin types names b g sites then some (sig, declared) else none
  | _ => none

-- An argument and destination must use the callee's actual type slots.
-- A missing parameter cannot match a missing argument.
def operands (raw : List (Block String)) (b : Block String) (line : String) : Bool :=
  match parseLine (raw.map Block.name) line with
  | some (_, .call dst k arg name) =>
    raw[k]?.any fun t => t.locals[0]?.any fun p =>
      decide (t.name = name ∧ b.locals[arg]? = some p ∧ b.locals[dst]? = some t.result)
  | some _ => true
  | none => false

/-- Table order is immaterial for the supplied declarations and graph.
Every measured function must be present, even when never called. Check
the cleanup inventory independently of which types are dropped. The
measured fragment has no constructions, including unused bindings. The
standalone checks have no publications, even of real definitions. -/
def Exact (pin : UnitKey) (types : List String) (raw : List (Block String))
    (ds : List Decl) (g : Graph) :=
  (ds.map Decl.index).Nodup ∧ (ds.map Decl.key).Nodup ∧
  (∀ x ∈ raw.zipIdx, x.2 ∈ ds.map Decl.index) ∧
  (∀ d ∈ ds, ∃ b ∈ raw[d.index]?, d.key = ⟨pin, b.name, .function⟩ ∧
    signature types b = some d.signature ∧
    (g.node d.key).bind (definition pin types (raw.map Block.name) b g) =
      some (d.signature, b.declared)) ∧
  (∀ n ∈ g.nodes, n.key.kind = .function → n.key ∈ ds.map Decl.key) ∧
  (∀ b ∈ raw, ∀ line ∈ b.code, operands raw b line = true) ∧
  Cleanup.Exact pin types g ∧ g.witnesses.isEmpty = true ∧ g.publications.isEmpty = true

instance (pin : UnitKey) (types : List String) (raw : List (Block String))
    (ds : List Decl) (g : Graph) : Decidable (Exact pin types raw ds g) := by
  unfold Exact
  infer_instance

/-- The caller cannot choose a separate type table, function order or graph
for declaration checking. Both checks consume the same snapshot. -/
def check (pin : UnitKey) (text : String) (c : Inventory) (cs : List FieldDrop.Claim)
    (ds : List Decl) (g : Graph) (a : Assignment) : Bool :=
  decide (Pinned.check pin text c cs g a = some true) &&
  (readTable (linesOf text)).any fun table =>
    (readBodies (linesOf text)).any fun raw => decide (Exact pin table.types raw ds g)

variable {pin : UnitKey} {text : String} {c : Inventory} {cs : List FieldDrop.Claim}
  {ds : List Decl} {g : Graph} {a : Assignment} {types names : List String}
  {raw : List (Block String)} {k : Nat} {b : Block String}

theorem accepted (h : check pin text c cs ds g a = true) :
    Pinned.check pin text c cs g a = some true ∧
    ∃ table raw, readTable (linesOf text) = some table ∧
      readBodies (linesOf text) = some raw ∧ Exact pin table.types raw ds g := by
  obtain ⟨ok, rest⟩ := Bool.and_eq_true_iff.mp h
  obtain ⟨table, parsed, bodies⟩ := any_some rest
  obtain ⟨bs, read, exactTable⟩ := any_some bodies
  exact ⟨of_decide_eq_true ok, table, bs, parsed, read, of_decide_eq_true exactTable⟩

/-- Check all physical rows, including top-level witness declarations. In
these measured spellings the three tokens are absent in every position. -/
def ConstructionFree (text : String) : Prop :=
    ∀ row ∈ linesOf text, "bind" ∉ Input.words row ∧ "dyn-bind" ∉ Input.words row ∧
      "witness" ∉ Input.words row

/-- Independent of instruction decoding and of the candidate, including
for the separately pinned re-emission. -/
theorem no_construction_rows (known : Pinned.checkedText pin = some text) :
    ConstructionFree text := by
  have all : ∀ item ∈ Pinned.files, ConstructionFree item.2 := by
    unfold ConstructionFree
    decide +kernel
  unfold Pinned.checkedText at known
  generalize found : Pinned.files.find? (fun item => decide (pin = item.1)) = hit at known
  cases hit with
  | none => contradiction
  | some item =>
    cases Option.some.inj known
    exact all item (List.mem_of_find?_eq_some found)

/-- Both inventories are empty. No physical construction goes unwitnessed,
and no graph witness can claim an origin, even at a real instruction. -/
theorem constructions (h : check pin text c cs ds g a = true) :
    ConstructionFree text ∧ g.witnesses = [] := by
  obtain ⟨ok, _, _, _, _, matched⟩ := accepted h
  obtain ⟨_, _, _, _, _, _, _, empty, _⟩ := matched
  exact ⟨no_construction_rows (Pinned.accepted ok).1, List.isEmpty_iff.mp empty⟩

/-- Hold every other input fixed. The empty list is the unique witness
inventory that preserves acceptance. No origin numbering is assumed. -/
theorem witnesses_iff (h : check pin text c cs ds g a = true) (ws : List Witness) :
    check pin text c cs ds { g with witnesses := ws } a = true ↔ ws = [] := by
  constructor
  · intro ok
    exact (constructions ok).2
  · intro empty
    rw [empty, ← (constructions h).2]
    exact h

/-- The runner checks each file alone, with no unit interface to publish.
This fixes the expected export inventory independently of the graph. A
function name or ceiling in the text grants no export slot. Using these
same bytes as a unit provider would require a separate comparison. -/
def standalone (pin : UnitKey) : Option (String × List Publication) :=
  (Pinned.checkedText pin).map fun text => (text, [])

/-- Recover the full standalone measurement, including the separately
pinned re-emission. Unknown inputs have no measurement at all. -/
theorem publications (h : check pin text c cs ds g a = true) :
    standalone pin = some (text, g.publications) ∧ g.publications = [] := by
  obtain ⟨ok, _, _, _, _, matched⟩ := accepted h
  obtain ⟨_, _, _, _, _, _, _, _, empty⟩ := matched
  have absent := List.isEmpty_iff.mp empty
  refine ⟨?_, absent⟩
  simp only [standalone, (Pinned.accepted ok).1, absent, Option.map_some']

/-- Holding all other inputs fixed, a proposed publication list preserves
acceptance exactly when it matches the independent measurement in full. -/
theorem publications_iff (h : check pin text c cs ds g a = true) (ps : List Publication) :
    check pin text c cs ds { g with publications := ps } a = true ↔
      standalone pin = some (text, ps) := by
  constructor
  · intro ok
    exact (publications ok).1
  · intro matched
    rw [(publications h).1] at matched
    cases Option.some.inj matched
    exact h

structure Bound (pin : UnitKey) (types names : List String) (ds : List Decl) (g : Graph)
    (k : Nat) (b : Block String) (d : Decl) (n : Node) : Prop where
  member : d ∈ ds
  index : d.index = k
  key : d.key = ⟨pin, b.name, .function⟩
  mapped : signature types b = some d.signature
  found : g.node d.key = some n
  present : n ∈ g.nodes
  target : n.key = d.key
  defined : ∃ sites, n.body = .defined d.signature b.declared sites ∧
    Sites.check pin types names b g sites = true
  unique : ∀ e ∈ ds, e.index = k ∨ e.key = d.key → e = d
  only : ∀ m ∈ g.nodes, m.key = d.key → m = n

theorem Exact.declaration (h : Exact pin types raw ds g) (v : Valid g a)
    (slot : raw[k]? = some b) : ∃ d n, Bound pin types (raw.map Block.name) ds g k b d n := by
  obtain ⟨numbers, keys, complete, checked, _⟩ := h
  obtain ⟨d, member, index⟩ :=
    List.mem_map.mp (complete (b, k) (List.mk_mem_zipIdx_iff_getElem?.mpr slot))
  change d.index = k at index
  obtain ⟨other, hit, key, mapped, body⟩ := checked d member
  change raw[d.index]? = some other at hit
  rw [index, slot] at hit
  cases Option.some.inj hit
  obtain ⟨n, found, sig⟩ := Option.bind_eq_some.mp body
  obtain ⟨present, target⟩ := node_found found
  refine ⟨d, n, member, index, key, mapped, found, present, target, ?_, ?_, ?_⟩
  · unfold definition at sig
    split at sig <;> try contradiction
    split at sig <;> try contradiction
    obtain ⟨rfl, rfl⟩ := Prod.mk.inj (Option.some.inj sig)
    exact ⟨_, by assumption, by assumption⟩
  · intro e he same
    rcases same with num | id
    · exact unique_key numbers he member (num.trans index.symm)
    · exact unique_key keys he member id
  · intro m hm id
    exact unique_key v.shape.unique.1 hm present (id.trans target.symm)

theorem Bound.declared {d : Decl} {n : Node} (h : Bound pin types names ds g k b d n) :
    n.declared = b.declared := by
  obtain ⟨_, body, _⟩ := h.defined
  simp only [Node.declared, body]

/-- The reverse direction covers every function node, including definitions
that are never called. The index and key select the same measured body. -/
theorem Exact.function (h : Exact pin types raw ds g) (v : Valid g a) {n : Node}
    (present : n ∈ g.nodes) (kind : n.key.kind = .function) :
    ∃ i b d, raw[i]? = some b ∧ Bound pin types (raw.map Block.name) ds g i b d n ∧
      n.declared = b.declared := by
  obtain ⟨e, mem, key⟩ := List.mem_map.mp (h.2.2.2.2.1 n present kind)
  obtain ⟨b, pos, _⟩ := h.2.2.2.1 e mem
  change raw[e.index]? = some b at pos
  obtain ⟨d, target, bound⟩ := h.declaration v pos
  have same := bound.unique e mem (Or.inl rfl)
  subst e
  cases bound.only n present key.symm
  exact ⟨d.index, b, d, pos, bound, bound.declared⟩

/-- The L1 trace bound is now the one read from this body's authority row. -/
theorem Bound.trace {d : Decl} {n : Node} {row events : Row} {boundary : Bool}
    (h : Bound pin types names ds g k b d n) (v : Valid g a) (written : b.declared = some row)
    (walk : Trace g boundary n events) : Included events row :=
  declared_ceiling_preserved v.checked (h.declared.trans written) walk

theorem Bound.slots {d : Decl} {n : Node} (h : Bound pin types names ds g k b d n) :
    ∃ p param result, b.locals[0]? = some p ∧ typeToken types p = some param ∧
      typeToken types b.result = some result ∧ d.signature = "(" ++ param ++ ")->" ++ result := by
  obtain ⟨p, slot, rest⟩ := Option.bind_eq_some.mp h.mapped
  obtain ⟨param, arg, rest⟩ := Option.bind_eq_some.mp rest
  obtain ⟨result, ret, eq⟩ := Option.bind_eq_some.mp rest
  exact ⟨p, param, result, slot, arg, ret, (Option.some.inj eq).symm⟩

/-- Even through an alias, the L1 contract names the owner, signature and
optional ceiling of this declaration. Equal signatures never select a key. -/
theorem Bound.contract {d : Decl} {n : Node} {ref : Id} (h : Bound pin types names ds g k b d n)
    (v : Valid g a) (hit : Resolves g ref n) :
    ∃ s c, summaryAt g a ref = some s ∧ s.contract = some c ∧
      c.binding.function = d.key ∧ c.signature = d.signature ∧
      s.declared = b.declared ∧ c.declared = b.declared := by
  obtain ⟨r, row, _⟩ := (v.shape.nodes n h.present).2.2
  obtain ⟨sites, body, _⟩ := h.defined
  refine ⟨n.summary r, ⟨⟨pin, b.name⟩, d.signature, b.declared, effective n.declared r⟩,
    v.shape.summary_at.mpr ⟨n, r, hit, row, rfl⟩, ?_, h.key.symm, rfl, h.declared, rfl⟩
  simp only [Node.summary, body, h.target, h.key]

variable {l : Framing.Layout}

/-- Recover declarations against the independently framed type and
function rows. No additional table is a premise. -/
theorem measured (m : Framing.Measured pin l) (h : check pin text c cs ds g a = true) :
    linesOf text = l.rows ∧ Valid g a ∧
    Exact pin l.types (l.functions.map Framing.Function.block) ds g := by
  obtain ⟨ok, table, bs, parsed, read, matched⟩ := accepted h
  obtain ⟨_, lines, layout, _⟩ := Framing.accepted m ok
  rw [lines, m.2.2.2] at read
  cases Option.some.inj read
  cases Option.some.inj (layout.symm.trans parsed)
  exact ⟨lines, (Pinned.accepted ok).2.2.2.1, matched⟩

/-- The header and origin occupy the first two rows in these layouts.
Every required type slot has its unique cleanup, and every graph cleanup
comes from an actual type row of this same measured text. -/
theorem cleanups (m : Framing.Measured pin l) (h : check pin text c cs ds g a = true) :
    (∀ i row, Cleanup.expanded l.types = true → l.types[i]? = some row →
      ∃ n, Cleanup.Bound pin l.types g i row n) ∧
    ∀ n ∈ g.nodes, n.key.kind = .cleanup → ∃ i row,
      Framing.TypeAt (linesOf text) l.types i row ∧ Cleanup.Bound pin l.types g i row n := by
  obtain ⟨lines, v, _, _, _, _, _, _, inventory, _⟩ := measured m h
  refine ⟨fun _ _ => inventory.typeSlot v, ?_⟩
  intro n present kind
  obtain ⟨i, row, bound⟩ := inventory.node v present kind
  refine ⟨i, row, ?_, bound⟩
  rw [lines]
  exact Framing.type_row bound.slot

/-- Every measured definition has a matching graph node. A present node
without a ceiling gives some none, distinct from a failed lookup and a
present empty ceiling. No call, reference or graph order is assumed. -/
theorem ceiling (m : Framing.Measured pin l) (h : check pin text c cs ds g a = true)
    {f : Framing.Function} (slot : l.functions[k]? = some f) :
    (g.node ⟨pin, f.name, .function⟩).map Node.declared = some (f.bound.map Prod.snd) := by
  obtain ⟨_, v, matched⟩ := measured m h
  obtain ⟨d, n, bound⟩ := matched.declaration v (k := k) (b := f.block)
    (by rw [List.getElem?_map, slot]; rfl)
  have key : d.key = ⟨pin, f.name, .function⟩ := bound.key
  rw [← key, bound.found]
  exact congrArg some bound.declared

/-- Relate every physical instruction in the measured definition to its
complete list of site actions. Each site in the definition is accounted for
at an actual row, including in bodies with no calls or drops. -/
theorem actions (m : Framing.Measured pin l) (h : check pin text c cs ds g a = true)
    {i : Nat} {f : Framing.Function} (slot : l.functions[i]? = some f) :
    ∃ d n sites, Bound pin l.types (l.functions.map Framing.Function.name) ds g i f.block d n ∧
      n.body = .defined d.signature f.block.declared sites ∧
      (∀ j line, f.code[j]? = some line →
        (linesOf text)[(l.beforeCode i f).length + j]? = some line ∧
        ∃ loc op, parseLine (l.functions.map Framing.Function.name) line = some (loc, op) ∧
          Sites.At pin l.types f.block g j op (Sites.atOrdinal sites j)) ∧
      ∀ s ∈ sites, s ∈ Sites.atOrdinal sites s.ordinal ∧
        ∃ line, f.code[s.ordinal]? = some line := by
  obtain ⟨lines, v, matched⟩ := measured m h
  obtain ⟨d, n, bound⟩ := matched.declaration v (k := i) (b := f.block)
    (by rw [List.getElem?_map, slot]; rfl)
  rw [List.map_map] at bound
  obtain ⟨sites, body, checked⟩ := bound.defined
  obtain ⟨forward, back⟩ := Sites.correspondence checked
  refine ⟨d, n, sites, bound, body, ?_, back⟩
  intro j line row
  exact ⟨by rw [lines]; exact Framing.code_row slot row, forward j line row⟩

/-- Start from a physical instruction, recover its numeric target and actual
argument and result slots, and follow the corresponding edge to that same
unique definition. No caller-supplied declaration or lookup is assumed. -/
theorem call (m : Framing.Measured pin l) (h : check pin text c cs ds g a = true)
    {i j dst arg : Nat} {f : Framing.Function} {line loc name : String}
    (fn : l.functions[i]? = some f) (slot : f.code[j]? = some line)
    (op : parseLine (l.functions.map Framing.Function.name) line = some (loc, .call dst k arg name)) :
    (linesOf text)[(l.beforeCode i f).length + j]? = some line ∧
    ∃ t p d child, l.functions[k]? = some t ∧ t.name = name ∧
      t.block.locals[0]? = some p ∧ f.block.locals[arg]? = some p ∧
      f.block.locals[dst]? = some t.block.result ∧
      Bound pin l.types (l.functions.map Framing.Function.name) ds g k t.block d child ∧
      ∃ n ∈ g.nodes, n.key = ⟨pin, f.name, .function⟩ ∧ ∃ ref,
        Direct.CallsAt n j ref ∧ (.function, ref) ∈ n.edges ∧ Resolves g ref child := by
  obtain ⟨lines, v, matched⟩ := measured m h
  let raw := l.functions.map Framing.Function.block
  have read : readBodies (linesOf text) = some raw := by rw [lines]; exact m.2.2.2
  have body : raw[i]? = some f.block := by
    unfold raw
    rw [List.getElem?_map, fn]
    rfl
  have parsed : parseLine (raw.map Block.name) line = some (loc, .call dst k arg name) := by
    simpa only [raw, List.map_map, Function.comp_def, Framing.Function.block] using op
  have typed := matched.2.2.2.2.2.1 f.block (List.mem_of_getElem? body) line (List.mem_of_getElem? slot)
  unfold operands at typed
  rw [parsed] at typed
  obtain ⟨target, pos, actual⟩ := any_some typed
  obtain ⟨p, param, args⟩ := any_some actual
  obtain ⟨same, argument, result⟩ := of_decide_eq_true args
  obtain ⟨d, child, bound⟩ := matched.declaration v pos
  obtain ⟨n, present, owner, ref, dest, site, edge, resolves, key⟩ :=
    Pinned.call_edge (accepted h).1 read body slot parsed
  simp only [raw, List.map_map] at bound
  have eq := bound.only dest resolves.1 (by rw [key, bound.key, same])
  rw [List.getElem?_map] at pos
  obtain ⟨t, atIndex, rfl⟩ := Option.map_eq_some'.mp pos
  exact ⟨by rw [lines]; exact Framing.code_row fn slot, t, p, d, child, atIndex, same,
    param, argument, result, bound, n, present, owner, ref, site, edge, eq ▸ resolves⟩

theorem duplicate (h : ¬ (ds.map Decl.index).Nodup) :
    check pin text c cs ds g a = false := by
  cases ok : check pin text c cs ds g a with
  | false => rfl
  | true =>
    obtain ⟨_, _, _, _, _, matched⟩ := accepted ok
    exact False.elim (h matched.1)

namespace Fixture
open Pinned.Fixture Coverage.Fixture Direct.Fixture FieldDrop.Fixture

-- Independent candidates. The shared signature is intentional.
def provider : Decl := ⟨0, ⟨directPin, "provider::release", .function⟩, "(t7:File)->t0:()"⟩
def app : Decl := ⟨1, ⟨directPin, "app::close", .function⟩, "(t7:File)->t0:()"⟩
def handles : Decl := ⟨0, ⟨fieldPin, "release", .function⟩, "(t9:Handles)->t0:()"⟩

def directCheck (ds : List Decl) (graph : Graph) :=
  check directPin directText direct [] ds graph Direct.Fixture.rows
def fieldCheck (ds : List Decl) (graph : Graph) :=
  check fieldPin fieldText field originalClaims ds graph FieldDrop.Fixture.rows

theorem originals :
    directCheck [provider, app] (fixture release) = true ∧
    fieldCheck [handles] originalGraph = true ∧
    directCheck [app, provider] (fixture release) = true := by
  decide +kernel

-- Instantiate the actual row and both numeric positions for *any* passing
-- declarations and graph. The call may use an alias in the L1 descriptor.
theorem direct_contract (h : check directPin directText c cs ds g a = true) :
    (linesOf directText)[22]? = some "@18 call 1 0 0" ∧
    ∃ n ∈ g.nodes, n.key = app.key ∧ ∃ ref s contract,
      Direct.CallsAt n 0 ref ∧ summaryAt g a ref = some s ∧ s.contract = some contract ∧
      contract.binding.function = provider.key ∧ contract.signature = provider.signature ∧
      contract.declared = some (Resource.labels .file) := by
  let f := Framing.direct.functions[1]
  obtain ⟨row, t, _, d, child, pos, _, _, _, _, bound, n, hn, key, ref, site, _, hit⟩ :=
    call Framing.originals.1 h (i := 1) (f := f) (j := 0) (line := "@18 call 1 0 0")
      (loc := "@18") (dst := 1) (k := 0) (arg := 0) (name := "provider::release") rfl rfl rfl
  have target : t = Framing.direct.functions[0] := (Option.some.inj pos.symm)
  subst t
  obtain ⟨s, contract, summary, present, id, sig, _, declared⟩ :=
    bound.contract (measured Framing.originals.1 h).2.1 hit
  have mapped : some provider.signature = some d.signature := bound.mapped
  exact ⟨row, n, hn, key, ref, s, contract, site, summary, present,
    id.trans bound.key, sig.trans (Option.some.inj mapped).symm, declared⟩

-- Only change the first definition's signature. Leave all edges, rows,
-- claims about drops, numeric operands and the two input files untouched.
def replaceSig (g : Graph) (wrong : String) : Graph :=
  { g with nodes := g.nodes.modify 0 fun n =>
    match n.body with
    | .defined _ bound sites => { n with body := .defined wrong bound sites }
    | _ => n }

theorem wrong_signature :
    let badCall := replaceSig (fixture release) "(t6:f64)->t0:()"
    let badDrop := replaceSig originalGraph "(t9:Handles)->t1:bool"
    Pinned.check directPin directText direct [] badCall Direct.Fixture.rows = some true ∧
    Pinned.check fieldPin fieldText field originalClaims badDrop FieldDrop.Fixture.rows =
      some true ∧
    directCheck [provider, app] badCall = false ∧ fieldCheck [handles] badDrop = false ∧
    directCheck [{ provider with signature := "(t6:f64)->t0:()" }, app] badCall = false ∧
    fieldCheck [{ handles with signature := "(t9:Handles)->t1:bool" }] badDrop = false := by
  decide +kernel

-- Keep both distinct keys and both signatures while assigning slot zero
-- twice. Also repeat identical records without losing any valid entry.
theorem duplicate_target :
    directCheck [provider, { app with index := 0 }] (fixture release) = false ∧
    directCheck [provider, app, provider] (fixture release) = false ∧
    fieldCheck [handles, handles] originalGraph = false := by
  exact ⟨duplicate (by decide +kernel), duplicate (by decide +kernel), duplicate (by decide +kernel)⟩

theorem identities :
    directCheck [{ provider with index := 1 }, { app with index := 0 }] (fixture release) = false ∧
    directCheck [provider, { app with key := provider.key }] (fixture release) = false ∧
    directCheck [provider, app] (fixture app.key) = false ∧
    fieldCheck [{ handles with key := { handles.key with scope := directPin } }] originalGraph =
      false ∧ fieldCheck [] originalGraph = false ∧ fieldCheck [handles, app] originalGraph = false := by
  decide +kernel

theorem call_types :
    let blocks := Framing.direct.functions.map Framing.Function.block
    let caller : Block String := ⟨"app::close", 0, none, [7, 0], []⟩
    operands blocks caller "@18 call 1 0 0" = true ∧
    operands blocks caller "@18 call 1 0 1" = false ∧
    operands blocks caller "@18 call 0 0 0" = false ∧
    operands blocks caller "@18 call 1 2 0" = false := by
  decide +kernel

end Fixture
end Vva.UnitEffects.Scoped
