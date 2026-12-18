import FileLink
import FileLinkInput
import Bundle

/-!
The exact File split in tests/fixtures/authority_ceiling.vva. QuoteIR
retains every row of the instrumented run. Describe the two admitted
provider bodies separately, with the same interface identity. Only the
first is the provider selected by the original measurement.
-/
namespace Vva.UnitEffects.FileLink.Fixture

def provider : UnitKey := ⟨"provider",
  "b17083e38820e78e3f4a30a12614f681be57867cbfef4d4e14527cd0260380f9"⟩
def app : UnitKey := ⟨"app",
  "e24b262cea78912a92df2e55b4e0c21dd1055de6ca16c568871889d06c4114f5"⟩

def types := ["type \"()\" unit", "type \"bool\" bool", "type \"i32\" int 32 signed",
  "type \"i64\" int 64 signed", "type \"usize\" int 64 unsigned", "type \"u8\" int 8 unsigned",
  "type \"f64\" f64", "type \"File\" file"]
def preludeRows := ["velvalia-ir 1", "source \"direct.vva\""] ++ types
def typeMap := (List.range types.length).map fun i => (i, i)
def fileRow := Resource.labels .file
-- The complete type tables and both maps below are identities on these
-- eight declarations. The signature convention is specific to this layout.
def signature := "(t7:File)->t0:()"
def release : Contract := ⟨⟨provider, "provider::release"⟩, signature, some fileRow, fileRow⟩
def close : Contract := ⟨⟨app, "app::close"⟩, signature, some fileRow, fileRow⟩
def origin (u : UnitKey) (c : Contract) : Binding := ⟨u, c.binding.name⟩
def slot (u : UnitKey) (c : Contract) : Slot := (origin u c, (origin u c).function, c)
def entry := release.binding.function
def imported := (origin app release).function
def root := close.binding.function
def ty (u : UnitKey) (i : Nat) : Id := ⟨u, "t" ++ toString i, .cleanup⟩

def header (c : Contract) (location : String) :=
  ["fn \"" ++ c.binding.name ++ "\" 1 0"] ++
  (c.declared.toList.map fun r => "authority " ++ location ++
    String.join (r.map fun op => " \"" ++ op.name ++ "\"")) ++ ["local \"owned\" 7 let"]
def providerHeader := header release "@0/7:3"
def appHeader := header close "@0/17:2"
def stubRows := providerHeader ++ ["endfn"]
def appCode := ["@18:1 call 1 0 0", "@19:1 return 1"]
def appIR := preludeRows ++ stubRows ++ appHeader ++ ["local \"done\" 0 let"] ++ appCode ++ ["endfn"]
def appInterface := preludeRows ++ appHeader ++ ["endfn"] ++ stubRows
def providerInterface := preludeRows ++ stubRows

inductive Version where
  | current
  | late

def code : Version → List String
  | .current => ["@8:1 drop 0", "@9:1 unit 1", "@10:1 return 1"]
  | .late => ["@9:1 unit 1", "@8:1 drop 0", "@10:1 return 1"]

def providerIR (v : Version) :=
  preludeRows ++ providerHeader ++ ["local \"done\" 0 let"] ++ code v ++ ["endfn"]

private def pairRows (what : String) (pairs : List (Nat × Nat)) :=
  pairs.map fun (i,j) => what ++ " " ++ toString i ++ " " ++ toString j

private def unitName (u : UnitKey) := u.principal ++ " " ++ u.identity
private def unitRow (u : UnitKey) (input body : String) :=
  String.intercalate " " ["unit", u.principal, input, u.identity, body]
private def bindingRow (tag : String) (b : Binding) (r : Row) :=
  String.intercalate " " ([tag, unitName b.owner, b.name] ++ r.map Operation.name)

private def providerTable (p : Contract) :=
  pairRows "type" typeMap ++
    [bindingRow "local 0 false true" p.binding fileRow,
     bindingRow "public 0 true" p.binding p.row]

private def appTable (p a : Contract) :=
  ["depends " ++ unitName provider] ++ pairRows "type" typeMap ++
    [bindingRow "local 0 true true" p.binding p.row,
     bindingRow "local 1 false true" a.binding fileRow,
     bindingRow "public 0 true" a.binding a.row,
     bindingRow "public 1 false" p.binding p.row]

def providerRecord (v : Version) : List String :=
  let identity := match v with
    | .current => unitRow provider "provider-input"
        "7c5636b46dbb3f51356efb9dadd014b2b8904047d4dad0762e86f979e3b44943"
    | .late => unitRow provider "late-input"
        "c2776337cf9a9e9b247eb5b01b34fd231ab4569c9686153c67b29c81245d3ea6"
  [identity] ++ providerTable release ++ providerIR v ++ providerInterface

def appRecord : List String :=
  [unitRow app "app-input" "717d0cf1f4dbfa83aeb8b79d124ed9b0cc82055e17d23d61d57f990c74df75f3"] ++
    appTable release close ++ appIR ++ appInterface

def maps := pairRows "import-type" typeMap ++ pairRows "import-function" [(0, 0)]
def capture := providerRecord .current ++ maps ++ appRecord ++ providerRecord .late ++
  ["ok authority ceiling IR and units: text/binary refusals, honest twins, authenticated imports and exact fact/verdict parity"]

set_option maxRecDepth 4096 in
/-- Includes both whole local programs, both projected interfaces, all
local and public bindings, raw and exported rows, and the admitted twin. -/
theorem measured : Capture.rows = capture := by decide +kernel

private def cleanups (u : UnitKey) : List (Id × Form) :=
  ((List.range 7).map fun i => (ty u i, .scalar)) ++ [(ty u 7, .file)]
private def cleanupRows (u : UnitKey) : Assignment :=
  ((List.range 7).map fun i => (ty u i, [])) ++ [(ty u 7, fileRow)]

def ownerForm (v : Version) : Form :=
  .drop release.signature release.declared ((code v).idxOf "@8:1 drop 0") (ty provider 7)
def callerForm : Form := .call close.signature close.declared 0 imported

def providerView (v : Version) : View :=
  ⟨provider, 0, [], (entry, ownerForm v) :: cleanups provider,
    (entry, fileRow) :: cleanupRows provider, [slot provider release]⟩

-- The local order is release, close. Projection sorts names and publishes
-- close, release. The second slot retains the provider's binding.
def appView : View :=
  ⟨app, 1, [provider], [(imported, .stub release), (root, callerForm)] ++ cleanups app,
    [(imported, release.row), (root, fileRow)] ++ cleanupRows app,
    [slot app close, slot app release]⟩

def selection : Selection := ⟨imported, release.binding⟩
def caller : Node := ⟨root, callerForm.body⟩
def stub : Node := ⟨imported, .imported release⟩
def owner (v : Version) : Node := ⟨entry, (ownerForm v).body⟩
def file : Node := ⟨ty provider 7, .cleanup [] (.resource .file)⟩

-- The wire layout is fixed by measured. Read numeric references from
-- those rows before constructing the two graphs and the selection.
private def table (wire : List String) (offset size : Nat) : Option (List (List String)) := do
  let t ← Bundle.parse ((wire.drop offset).take size)
  guard (t.types == types && t.members.isEmpty)
  return t.bodies

private def contract (u : UnitKey) (loc : String) (rows : List String) : Option Contract := do
  let ["fn ", name, " 1 0"] := Input.splitChar '"' (← rows.head?) | none
  let c : Contract := ⟨⟨u, name⟩, signature, some fileRow, fileRow⟩
  guard (rows == header c loc)
  return c

private def mapping (wire : List String) : Option (Nat × Nat) := do
  guard ((wire.drop 43).take 8 == pairRows "import-type" typeMap)
  let ["import-function", src, dst] := Input.words (← wire[51]?) | none
  return (← Input.decimal src.toList, ← Input.decimal dst.toList)

private def calleeSlot (user : List String) : Option Nat := do
  let [call, ret] := user.drop 4 | none
  let ["call", "1", callee, "0"] ← Bundle.opWords call | none
  guard (Bundle.opWords ret == some ["return", "1"])
  Input.decimal callee.toList

private def dropSite (definition : List String) : Option (Nat × Nat) := do
  let ops ← (definition.drop 4).mapM Bundle.opWords
  let i := ops.idxOf ["drop", "0"]
  guard (ops.eraseIdx i == [["unit", "1"], ["return", "1"]] && i < ops.length)
  let arg ← Bundle.localType (← definition[2]?)
  guard (types[arg]? == some "type \"File\" file")
  return (i, arg)

private def providerSide (wire : List String) (start src : Nat) :
    Option (View × Contract × List String) := do
  let [definition] ← table wire (start + 11) 18 | none
  let projected ← table wire (start + 29) 14
  let exported ← projected[src]?
  guard (definition.take 3 == exported)
  let p ← contract provider "@0/7:3" exported
  guard ((wire.drop (start + 1)).take 10 == providerTable p)
  let (i, arg) ← dropSite definition
  let drop := Form.drop p.signature p.declared i (ty provider arg)
  let key := p.binding.function
  let view : View := ⟨provider, 0, [], (key, drop) :: cleanups provider,
    (key, p.row) :: cleanupRows provider, [slot provider p]⟩
  return (view, p, exported)

private def appSide (wire : List String) (dst : Nat) (p : Contract)
    (exported : List String) : Option (View × Id) := do
  let client ← table wire 66 21
  let [first, second] ← table wire 87 18 | none
  let user ← client[1]?
  guard (client[dst]? == some exported && user.take 3 == first &&
    exported == second && calleeSlot user == some dst)
  let a ← contract app "@0/17:2" first
  guard ((wire.drop 53).take 13 == appTable p a)
  let s := (origin app p).function
  let k := a.binding.function
  let call := Form.call a.signature a.declared 0 s
  let view : View := ⟨app, 1, [provider], [(s, .stub p), (k, call)] ++ cleanups app,
    [(s, p.row), (k, a.row)] ++ cleanupRows app, [slot app a, slot app p]⟩
  return (view, s)

/-- Specialize to the exact inventory, identity type maps and sorted
publication order of this fixture. The import map runs from provider
public slot to app local slot. The call operand indexes the latter. -/
def extract (wire : List String) (v : Version) : Option (View × View × Id × Binding) := do
  let start := match v with | .current => 0 | .late => 105
  let (src, dst) ← mapping wire
  let (left, p, exported) ← providerSide wire start src
  let (right, s) ← appSide wire dst p exported
  return (left, right, s, p.binding)

set_option maxRecDepth 4096 in
theorem measured_slots (v : Version) :
    extract Capture.rows v = some (providerView v, appView, imported, release.binding) := by
  cases v <;> decide +kernel

/-- The original measurement stays fixed. Compare the current program
separately from its interface, even for two identical graph projections. -/
def corresponds (body : List String) (p a : EffectUnit) (choices : List Selection) : Bool :=
  match extract Capture.rows .current with
  | some (left, right, source, via) =>
    decide (Capture.rows = capture ∧ body = providerIR .current ∧
      choices.map (fun s => (s.source, s.via)) = [(source, via)]) &&
    agrees p left && agrees a right
  | none => false

theorem correspondence {body : List String} {p a : EffectUnit} {choices : List Selection} :
    corresponds body p a choices = true ↔
    Capture.rows = capture ∧ body = providerIR .current ∧ choices = [selection] ∧
    p = (providerView .current).unit ∧ a = appView.unit := by
  simp only [corresponds, measured_slots, Bool.and_eq_true, decide_eq_true_eq, agrees_iff]
  constructor
  · rintro ⟨⟨⟨evidence, bytes, via⟩, left⟩, right⟩
    have eq := congrArg (List.map (fun s : Id × Binding => Selection.mk s.1 s.2)) via
    rw [List.map_map] at eq
    change choices.map id = [selection] at eq
    rw [List.map_id] at eq
    exact ⟨evidence, bytes, eq, left, right⟩
  · rintro ⟨evidence, rfl, rfl, rfl, rfl⟩
    exact ⟨⟨⟨evidence, rfl, rfl⟩, rfl⟩, rfl⟩

def link (body : List String) (p a : EffectUnit) (choices : List Selection) : Option Package :=
  if corresponds body p a choices then linkUnits [p, a] choices else none

set_option maxRecDepth 4096 in
/-- This concerns the same selected units and the same linked image. The
second app publication (local f0) keeps the original provider contract. -/
theorem linked {body : List String} {p a : EffectUnit} {choices : List Selection} {y : Package}
    (ok : link body p a choices = some y) :
    Capture.rows = capture ∧ body = providerIR .current ∧
    choices = [selection] ∧
    p.publications = [publish (slot provider release)] ∧
    a.publications = [publish (slot app close), publish (slot app release)] ∧
    y.graph.publications = p.publications ++ a.publications ∧
    Published y.graph y.rows (publish (slot provider release)) ∧
    Published y.graph y.rows (publish (slot app close)) ∧
    Published y.graph y.rows (publish (slot app release)) ∧
    Designated y release ∧ summaryAt y.graph y.rows imported = some release.summary ∧
    Resolves y.graph root caller ∧ Direct.CallsAt caller 0 imported ∧
    Resolves y.graph imported (owner .current) ∧
    (∀ n, Resolves y.graph imported n → n = owner .current) ∧
    TypedDrop.DropsAt (owner .current) 0 false file.key ∧ Resolves y.graph file.key file ∧
    Trace y.graph false caller fileRow ∧ Included fileRow (host (caller.summary fileRow).effects) ∧
    ∀ bound ∈ caller.declared, Included fileRow bound := by
  unfold link at ok
  split at ok
  next checked =>
    obtain ⟨actual, bytes, rfl, rfl, rfl⟩ := correspondence.mp checked
    have closure := linked_effect_closure ok
    have hp : (providerView .current).unit ∈ [(providerView .current).unit, appView.unit] :=
      List.mem_cons_self
    have ha : appView.unit ∈ [(providerView .current).unit, appView.unit] :=
      List.mem_cons_of_mem _ List.mem_cons_self
    have call : Direct.CallsAt caller 0 imported :=
      ⟨_, _, _, rfl, List.mem_cons_self⟩
    have drop : TypedDrop.DropsAt (owner .current) 0 false file.key :=
      ⟨_, _, _, rfl, List.mem_cons_self⟩
    have placeholder : stub ∈ appView.unit.nodes := List.mem_cons_self
    have cleanup : file ∈ (providerView .current).unit.nodes := by
      exact List.mem_of_getElem? (i := 8) rfl
    obtain ⟨localRoot, target, unique, reaches, designated, walk, bound⟩ :=
      transport (caller := caller) (stub := stub) (owner := owner .current) (file := file)
        (callAt := 0) (dropAt := 0) (raw := fileRow) (contract := release)
        ok hp ha (List.mem_cons_of_mem _ List.mem_cons_self) call
        (List.mem_cons_of_mem _ List.mem_cons_self) placeholder
        rfl List.mem_cons_self rfl drop cleanup rfl
    have pub := closure.records _ hp (publish (slot provider release)) List.mem_cons_self
    have closePub := closure.records _ ha (publish (slot app close)) List.mem_cons_self
    have again := closure.records _ ha (publish (slot app release))
      (List.mem_cons_of_mem _ List.mem_cons_self)
    have summary := closure.originals _ ha stub placeholder release.row List.mem_cons_self
    exact ⟨actual, bytes, rfl, rfl, rfl, closure.retained.publications,
      pub.2, closePub.2, again.2, designated, summary,
      localRoot, call, target, unique, drop, reaches, walk, bound⟩
  next => cases ok

end Vva.UnitEffects.FileLink.Fixture
