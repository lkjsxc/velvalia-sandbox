import UnitEffects
import OwnerMap
import OwnerMapInput

/-!
Complete measured rows from the checked Owner split, including every refused
candidate with its imports. The readers recover each candidate before any
check of the map.
-/
namespace Vva.UnitEffects.OwnerMap.Fixture

def provider : UnitKey := ⟨"provider",
  "4fecdb1a9b892831fbee38e1dd978c1a05529545a45cdd335496bfa459ce3530"⟩
def app : UnitKey := ⟨"app",
  "5e85e113b3da94f922063a27749ba9a5e96c48338ead04a561b911cb11c56289"⟩

def writes : Row := [.hostOp "stdout_write" (by decide +kernel)]
-- Both public tables have Owner at t7 and OwnerRef at t8. Signatures
-- use that common table, even for an app parameter at local t7.
def destructor (u : UnitKey) (name : String) : Contract :=
  ⟨⟨u, name⟩, "(t8:OwnerRef)->t0:()", some writes, writes⟩
def drop := destructor provider "provider::drop"
def decoy := destructor app "app::decoy"
def dispose : Contract := ⟨⟨app, "app::dispose"⟩, "(t7:Owner)->t0:()", some writes, writes⟩

private def primitives := ["type \"()\" unit", "type \"bool\" bool", "type \"i32\" int 32 signed",
  "type \"i64\" int 64 signed", "type \"usize\" int 64 unsigned", "type \"u8\" int 8 unsigned",
  "type \"f64\" f64"]
private def owner := "type \"Owner\" struct move \"value\" 3"
private def ref (i : Nat) := "type \"OwnerRef\" ref mut " ++ toString i
private def types := primitives ++ [owner, ref 7]
private def reversed := primitives ++ [ref 8, owner]

private def header (c : Contract) (pos param : String) (ty : Nat) :=
  ["fn \"" ++ c.binding.name ++ "\" 1 0"] ++
    (c.declared.toList.map fun row => "authority " ++ pos ++
      String.join (row.map fun op => " \"" ++ op.name ++ "\"")) ++
    ["local \"" ++ param ++ "\" " ++ toString ty ++ " let"]
private def self (c : Contract) := header c "@0/1:1" "self"
private def owned := header dispose "@0/5:1" "owned"
private def dropCode := ["local \"done\" 0 let", "@2:1 drop 0", "@3:1 unit 1", "@4:1 return 1"]
private def disposeCode := ["local \"done\" 0 let", "@6:1 drop 0", "@7:1 unit 1", "@8:1 return 1"]

def source : Table := ⟨types, [(7, 0)], [self drop 8 ++ dropCode]⟩
def exposed : Table := ⟨types, [(7, 0)], [self drop 8]⟩
def client (f : Nat) : Table := ⟨reversed, [(8, f)],
  [self decoy 7 ++ dropCode, self drop 7, owned 8 ++ disposeCode]⟩
def published : Table := ⟨types, [(7, 2)], [self decoy 8, owned 7, self drop 8]⟩

private def identityPairs (n : Nat) := (List.range n).map fun i => (i, i)
private def swapped := identityPairs 7 ++ [(7, 8), (8, 7)]
def projectProvider : Mapping := ⟨identityPairs 9, [(0, 0)]⟩
def imports : Mapping := ⟨swapped, [(0, 1)]⟩
def projectApp : Mapping := ⟨swapped, [(0, 0), (1, 2), (2, 1)]⟩

-- A second provider publishes the same types and promises no destructor.
def plain : UnitKey := ⟨"plain",
  "682683323cd9fc2c2b68a645460648ef70406687e1dbb74aa62f115c6390ca22"⟩
def bare : Table := ⟨types, [], []⟩
def selective : Mapping := {imports with functions := []}
-- The client before its import: every body is local.
def whole : Table := ⟨reversed, [(8, 1)],
  [self decoy 7 ++ dropCode, self drop 7 ++ dropCode, owned 8 ++ disposeCode]⟩

def message : Refusal → String
  | .untranslated => "import omits a referenced type or function"
  | .conflicting => "imported type has conflicting destructor claims"
  | .changed => "imported destructor was omitted, replaced or newly introduced"
def refusalRow (r : Refusal) := "refused E_UNIT 0/1:1 " ++ message r

structure Case where
  label : String
  imports : List (UnitKey × Table × Mapping)
  candidate : Table
  reason : Refusal
  deriving DecidableEq

-- Remove the whole owned-value function, leaving both borrowed receivers.
private def unusedStub := {client 1 with bodies := (client 1).bodies.dropLast}
private def unusedLocal := {whole with bodies := whole.bodies.dropLast}
private def unusedOmitted : Case :=
  ⟨"unused-provider-omitted", [(provider, exposed, imports)],
    {unusedStub with destructors := []}, .changed⟩
private def unusedAdded : Case :=
  ⟨"unused-plain-added", [(plain, bare, selective)], unusedLocal, .changed⟩

-- Only the inner type of the mapped OwnerRef is missing. Keep f0 → f1.
private def withoutOwner := {imports with types := identityPairs 7 ++ [(8, 7)]}
private def missingChild : Case :=
  ⟨"missing-child", [(provider, exposed, withoutOwner)], client 1, .untranslated⟩

/-- Refusals in the destructor loop. The type-child control fails earlier. -/
def cases : List Case :=
  [⟨"", [(provider, exposed, imports)], client 0, .changed⟩,
   ⟨"omitted", [(provider, exposed, imports)], {client 1 with destructors := []}, .changed⟩,
   ⟨"untranslated", [(provider, exposed, selective)], client 1, .untranslated⟩,
   ⟨"added", [(plain, bare, selective)], whole, .changed⟩,
   ⟨"conflicting", [(provider, exposed, imports), (plain, bare, selective)], client 1,
    .conflicting⟩,
   ⟨"plain-first", [(plain, bare, selective), (provider, exposed, imports)], client 1,
    .conflicting⟩, unusedOmitted, unusedAdded]

-- A client of both the provider and the app's re-export. Both claims
-- name its one stub.
def consumer : UnitKey := ⟨"client",
  "539cbc6a946cba9be5e29ec7db927b4c218f0d850769d23159e2e8399068cb62"⟩
def finish : Contract :=
  ⟨⟨consumer, "client::finish"⟩, "(t7:Owner)->t0:()", some writes, writes⟩
private def finishing := header finish "@0/5:1" "owned"
def joined : Table := ⟨reversed, [(8, 0)], [self drop 7, finishing 8 ++ disposeCode]⟩
def offered : Table := ⟨types, [(7, 1)], [finishing 7, self drop 8]⟩
def direct : Mapping := ⟨swapped, [(0, 0)]⟩
def through : Mapping := ⟨swapped, [(2, 0)]⟩
def projectClient : Mapping := ⟨swapped, [(0, 1), (1, 0)]⟩

private def pairs (tag : String) (xs : Pairs) :=
  xs.map fun (i, j) => tag ++ " " ++ toString i ++ " " ++ toString j
private def ir (t : Table) :=
  ["velvalia-ir 1", "source \"drop_contract.vva\""] ++ t.types ++
    pairs "destructor" t.destructors ++ t.bodies.flatMap (· ++ ["endfn"])
private def unitRow (u : UnitKey) (body : String) :=
  String.intercalate " " ["unit", u.principal, body, u.identity, body]
private def binding (tag : String) (c : Contract) (row : Row) :=
  String.intercalate " " ([tag, c.binding.owner.principal, c.binding.owner.identity,
    c.binding.name] ++ row.map Operation.name)

private def importRows (label : String) (imports : List (UnitKey × Table × Mapping)) :=
  ["candidate " ++ label] ++ imports.flatMap fun (u, _, m) =>
    ["import " ++ u.principal ++ " " ++ u.identity] ++ pairs "import-type" m.types ++
      pairs "import-function" m.functions
private def recorded (c : Case) :=
  importRows c.label c.imports ++ ir c.candidate ++ [refusalRow c.reason]

structure Admission where
  imports : List (UnitKey × Table × Mapping)
  unit : UnitKey
  accepted : Table
  reexport : Table
  right : Mapping
  deriving DecidableEq

def diamond : Admission :=
  ⟨[(provider, exposed, direct), (app, published, through)], consumer, joined, offered,
   projectClient⟩

def appFirst : Admission := { diamond with imports := diamond.imports.reverse }

-- Both import orders must yield the very same checked unit, including the
-- dependency order, bindings, effect rows and both IR tables.
private def admittedClient :=
  ["admitted", unitRow consumer "4d09661ba23dba7ba5bfcc6c42a8e0cede262c5bc375e543e833a7b85d24c09d",
   "depends " ++ app.principal ++ " " ++ app.identity,
   "depends " ++ provider.principal ++ " " ++ provider.identity] ++
  pairs "type" projectClient.types ++
  [binding "local 0 true true" drop drop.row, binding "local 1 false true" finish writes,
   binding "public 0 true" finish finish.row, binding "public 1 false" drop drop.row] ++
  ir joined ++ ir offered

private def unusedPublic : Table := ⟨types, [(7, 1)], [self decoy 8, self drop 8]⟩
private def unusedProject : Mapping := ⟨swapped, identityPairs 2⟩
private def unusedProvider : Admission :=
  ⟨unusedOmitted.imports, ⟨"app", "398375fbea9ea092bbaeb3a4f781f577564a7004c21f01baa8f0b52e67f935da"⟩,
    unusedStub, unusedPublic, unusedProject⟩
private def unusedPlain : Admission :=
  ⟨unusedAdded.imports, ⟨"app", "dc87d890d0e25b1b3ae7f142a2bae69e427cbbba57c2e5cd9835fb390076a98e"⟩,
    {unusedLocal with destructors := []}, {unusedPublic with destructors := []}, unusedProject⟩

private def admittedApp (label body : String) (a : Admission) (dep : UnitKey) (stub : Bool) :=
  let first := destructor a.unit decoy.binding.name
  let second := if stub then drop else destructor a.unit drop.binding.name
  importRows label a.imports ++
  ["admitted", unitRow a.unit body, "depends " ++ dep.principal ++ " " ++ dep.identity] ++
  pairs "type" a.right.types ++
  [binding "local 0 false true" first [],
   binding (if stub then "local 1 true true" else "local 1 false true") second
     (if stub then second.row else []),
   binding "public 0 true" first first.row,
   binding (if stub then "public 1 false" else "public 1 true") second second.row] ++
  ir a.accepted ++ ir a.reexport

def capture :=
  [unitRow provider "bcc907781f4ed385e74394e9163df4e4a5a6db51bf15c67e84a150f2b08f093a"] ++
  pairs "type" projectProvider.types ++
  [binding "local 0 false true" drop [], binding "public 0 true" drop drop.row] ++
  ir source ++ ir exposed ++ pairs "import-type" imports.types ++
  pairs "import-function" imports.functions ++
  [unitRow app "eb459b7b87db29e39e42cc0ba5836f595c88bb9d65aba3c8815932e84b14a7b8",
   "depends " ++ provider.principal ++ " " ++ provider.identity] ++ pairs "type" projectApp.types ++
  [binding "local 0 false true" decoy [], binding "local 1 true true" drop drop.row,
   binding "local 2 false true" dispose writes, binding "public 0 true" decoy decoy.row,
   binding "public 1 true" dispose dispose.row, binding "public 2 false" drop drop.row] ++
  ir (client 1) ++ ir published ++ ["candidate"] ++ ir (client 0) ++
  ["refused E_UNIT 0/1:1 imported destructor was omitted, replaced or newly introduced"] ++
  ((cases.drop 1).take 2).flatMap recorded ++
  [unitRow plain "e2722a6674134f672b8361038d0d8466d93a4cc4a141e4cda8e17a2d8ef13712"] ++
  pairs "type" (identityPairs 9) ++ ir bare ++ ["velvalia-ir 1"] ++ bare.types ++
  ((cases.drop 3).take 2).flatMap recorded ++ importRows "diamond" diamond.imports ++
  admittedClient ++ ((cases.drop 5).take 1).flatMap recorded ++
  ["control absent rows 3 empty 3", "control bare admitted"] ++
  importRows "diamond-app-first" appFirst.imports ++ admittedClient ++
  admittedApp "unused-provider" "88771d9f9214881e658df0a9422259e77d30dd6c63f5a72942c6ee24d9f3cdbe"
    unusedProvider provider true ++ recorded unusedOmitted ++ recorded unusedAdded ++
  admittedApp "unused-plain" "0fab6133e81618cd6308bdeaebad57fd2ab1766d03f1081396e13142ca6b2d53"
    unusedPlain plain false ++ recorded missingChild ++
  ["ok authority ceiling IR and units: text/binary refusals, honest twins, authenticated imports and exact fact/verdict parity"]

set_option maxRecDepth 8192

theorem measured : Capture.rows = capture := by decide +kernel

structure Split where
  definition : Table
  interface : Table
  left : Mapping
  transfer : Mapping
  accepted : Table
  reexport : Table
  right : Mapping
  refused : Table
  deriving DecidableEq

def sample : Split :=
  ⟨source, exposed, projectProvider, imports, client 1, published, projectApp, client 0⟩

/-- Section positions are fixed by the complete measurement. Read every
numeric pair, including both local-to-public type maps, and recover the
two function projections independently from their ordered symbols. -/
def read (rows : List String) : Option Split := do
  let part := fun start size => (rows.drop start).take size
  let p ← readTable (part 12 20)
  let i ← readTable (part 32 16)
  let a ← readTable (part 75 32)
  let r ← readTable (part 107 24)
  let bad ← readTable (part 132 32)
  let left ← projection p i (← (part 1 9).mapM (readPair "type"))
  let right ← projection a r (← (part 60 9).mapM (readPair "type"))
  let ts ← (part 48 9).mapM (readPair "import-type")
  let fs ← (part 57 1).mapM (readPair "import-function")
  return ⟨p, i, left, ⟨ts, fs⟩, a, r, right, bad⟩

theorem decoded : read Capture.rows = some sample := by decide +kernel

-- Follow the root local through its own body. The only three instructions
-- are a drop at ordinal zero, a unit initialization and a return.
private def dropped (body : List String) : Option Nat := do
  let ops ← (body.drop 4).mapM Bundle.opWords
  let [["drop", root], ["unit", "1"], ["return", "1"]] := ops | none
  let i ← Input.decimal root.toList
  guard (i == 0)
  Bundle.localType (← body[2 + i]?)

structure Route where
  owner : Nat
  field : Nat
  receiver : Nat
  function : Nat
  name : String
  deriving DecidableEq

/-- Both candidates have an actual matching receiver. Reading the selected
function does not assume which one is authorized by the provider. -/
def route (t : Table) : Option Route := do
  let caller ← t.bodies[2]?
  guard (symbol caller == some dispose.binding.name)
  let ty ← dropped caller
  let ["type", "\"Owner\"", "struct", "move", "\"value\"", field] :=
    Input.words (← t.types[ty]?) | none
  let f ← t.destructors.lookup ty
  let callee ← t.bodies[f]?
  let receiver ← Bundle.localType (← callee[2]?)
  guard (t.types[receiver]? == some (ref ty))
  return ⟨ty, ← Input.decimal field.toList, receiver, f, ← symbol callee⟩

def intended : Route := ⟨8, 3, 7, 1, drop.binding.name⟩
def alternate : Route := ⟨8, 3, 7, 0, decoy.binding.name⟩

theorem operands :
    route sample.accepted = some intended ∧ route sample.refused = some alternate ∧
    (sample.definition.bodies[0]?).bind dropped = some 8 ∧
    (sample.accepted.bodies[0]?).bind dropped = some 7 ∧
    sample.accepted.bodies[1]? = some (self drop 7) ∧
    sample.accepted.bodies = sample.refused.bodies ∧
    sample.accepted.types = sample.refused.types := by decide +kernel

theorem projections :
    Preserved sample.definition sample.interface sample.left ∧
    Preserved sample.accepted sample.reexport sample.right := by decide +kernel

/-- Even with arbitrary candidate registrations, the one at the mapped
Owner slot must name the unique mapped provider function. -/
theorem required_target {ds : Pairs}
    (h : Preserved exposed {client 1 with destructors := ds} imports) :
    ds.lookup 8 = some 1 := by
  obtain ⟨g, mapped, registered⟩ :=
    h.registered (i := 7) (j := 8) (f := 0) (by decide +kernel) rfl
  exact registered.trans mapped.symm

theorem single_target (f : Nat) : Preserved exposed (client f) imports ↔ f = 1 := by
  constructor
  · intro h
    exact Option.some.inj (required_target (ds := [(8, f)]) h)
  · rintro rfl
    decide +kernel

/-- No other mapped provider type has a destructor, so no client slot
they reach may acquire one. -/
theorem no_new_target {ds : Pairs}
    (h : Preserved exposed {client 1 with destructors := ds} imports) {p : Nat × Nat}
    (mapped : p ∈ imports.types) (other : p.1 ≠ 7) : ds.lookup p.2 = none := by
  apply h.absent (i := p.1) (j := p.2) mapped
  change List.lookup p.1 [(7, 0)] = none
  rw [List.lookup_cons, beq_false_of_ne other]
  rfl

/-- Omitted, replaced and added registrations all fail. The mapped
interface admits exactly one destructor list for this client. -/
theorem only_registration (ds : Pairs) :
    Preserved exposed {client 1 with destructors := ds} imports ↔ ds = [(8, 1)] := by
  constructor
  · intro h
    have firsts : ∀ d ∈ ds, d.1 = 8 := by
      intro (a, b) member
      have bound : a < 9 := (h.1.2.1.2 _ member).1
      have free : a ≠ 8 → ds.lookup a = none := by
        intro ne
        match a, bound with
        | 0, _ => exact no_new_target h (p := (0, 0)) (by decide) (by decide)
        | 1, _ => exact no_new_target h (p := (1, 1)) (by decide) (by decide)
        | 2, _ => exact no_new_target h (p := (2, 2)) (by decide) (by decide)
        | 3, _ => exact no_new_target h (p := (3, 3)) (by decide) (by decide)
        | 4, _ => exact no_new_target h (p := (4, 4)) (by decide) (by decide)
        | 5, _ => exact no_new_target h (p := (5, 5)) (by decide) (by decide)
        | 6, _ => exact no_new_target h (p := (6, 6)) (by decide) (by decide)
        | 7, _ => exact no_new_target h (p := (8, 7)) (by decide) (by decide)
        | 8, _ => exact (ne rfl).elim
      match Nat.decEq a 8 with
      | isTrue eq => exact eq
      | isFalse ne =>
        have same := List.lookup_eq_none_iff.mp (free ne) (a, b) member
        simp at same
    match ds, required_target h, firsts, h.1.2.1.1 with
    | [(a, b)], target, f, _ =>
      obtain rfl : a = 8 := f (a, b) List.mem_cons_self
      obtain rfl : b = 1 := by simpa [List.lookup] using target
      rfl
    | x :: y :: rest, _, f, unique =>
      have hx := f x List.mem_cons_self
      have hy := f y (List.mem_cons_of_mem _ List.mem_cons_self)
      simp [hx, hy] at unique
  · rintro rfl
    exact (single_target 1).mpr rfl

/-- Test only the imported destructor obligation on the two parsed client
tables. Neither the app publication nor the refusal diagnostic is an input. -/
def checkMap (s : Split) (t : Table) := decide (Preserved s.interface t s.transfer)

def decoyAccepted := (read Capture.rows).any fun s => checkMap s s.refused

theorem pair :
    (read Capture.rows).any (fun s => checkMap s s.accepted) = true ∧
    decoyAccepted = false ∧ sample.transfer.Valid sample.interface sample.refused := by
  rw [decoyAccepted, decoded]
  unfold Mapping.Valid Table.Valid Total
  decide +kernel

private def tagged (tag row : String) := (Input.words row).head? == some tag

/-- Read imports while an import row follows. Each names a unit row of this
capture and takes that unit's public table. -/
def readImports (known : List (UnitKey × Table)) :
    Nat → List String → Option (List (UnitKey × Table × Mapping) × List String)
  | 0, _ => none
  | fuel + 1, rows =>
    match rows with
    | [] => some ([], [])
    | head :: rest =>
      match Input.words head with
      | ["import", name, identity] => do
        let table ← known.lookup ⟨name, identity⟩
        let (ts, rest) := rest.span (tagged "import-type")
        let (fs, rest) := rest.span (tagged "import-function")
        let m : Mapping :=
          ⟨← ts.mapM (readPair "import-type"), ← fs.mapM (readPair "import-function")⟩
        let (more, rest) ← readImports known fuel rest
        return ((⟨name, identity⟩, table, m) :: more, rest)
      | _ => some ([], rows)

def readReason (row : String) : Option Refusal :=
  [Refusal.untranslated, .conflicting, .changed].find? fun r => refusalRow r == row

def readCase (known : List (UnitKey × Table)) (rows : List String) : Option Case := do
  let head :: rest := rows | none
  let ["candidate", label] := Input.words head | none
  let (imports, rest) ← readImports known rows.length rest
  return ⟨label, imports, ← readTable rest.dropLast, ← readReason (← rest.getLast?)⟩

def readUnit (row : String) : Option UnitKey := do
  let ["unit", name, _, identity, _] := Input.words row | none
  return ⟨name, identity⟩

/-- The second provider's public table has only type rows. -/
private def readKnown (rows : List String) (s : Split) : Option (List (UnitKey × Table)) := do
  let p ← readUnit (← rows[0]?)
  let a ← readUnit (← rows[58]?)
  let q ← readUnit (← rows[253]?)
  let "velvalia-ir 1" :: shared := (rows.drop 274).take 10 | none
  guard (shared.all (tagged "type"))
  return [(p, s.interface), (a, s.reexport), (q, ⟨shared, [], []⟩)]

def readCases (rows : List String) : Option (List Case) := do
  let part := fun start size => (rows.drop start).take size
  let s ← read rows
  let known ← readKnown rows s
  let p ← readUnit (← rows[0]?)
  let reason ← readReason (← rows[164]?)
  let rest ← [part 165 44, part 209 44, part 284 48, part 332 55, part 471 55,
    part 684 36, part 720 40, part 833 44].mapM (readCase known)
  return ⟨"", [(p, s.interface, s.transfer)], s.refused, reason⟩ :: rest

theorem refusals_read : readCases Capture.rows = some (cases ++ [missingChild]) := by decide +kernel

/-- Each destructor refusal has the production reason. -/
theorem refused :
    ∀ c ∈ cases, verdict (c.imports.map (·.2)) c.candidate = some c.reason := by decide +kernel

/-- All tables are valid and every map is injective and in range. -/
theorem wellformed :
    ∀ c ∈ cases ++ [missingChild], ∀ im ∈ c.imports,
      im.2.2.Selective im.2.1 c.candidate := by decide +kernel

/-- The only reference shape in these tables. Look up the child of each
mapped mutable reference in the source type map. -/
private def missingInner (src : Table) (m : Mapping) : Option Nat :=
  m.types.findSome? fun (i, _) => do
    let ["type", _, "ref", "mut", inner] := Input.words (← src.types[i]?) | none
    let child ← Input.decimal inner.toList
    guard (m.types.lookup child).isNone
    return child

-- The two single-import controls each omit just one translation. Only
-- the function omission reaches the destructor check in production.
private def fixtureVerdict (ims : List (Table × Mapping)) (dst : Table) : Option Refusal :=
  if ims.any (fun (t, m) => (missingInner t m).isSome) then some .untranslated
  else verdict ims dst

theorem translation_sites :
    missingInner exposed selective = none ∧ expected exposed selective 7 = none ∧
    missingInner exposed withoutOwner = some 7 ∧ expected exposed withoutOwner 7 = some (some 1) ∧
    verdict (missingChild.imports.map (·.2)) missingChild.candidate = none ∧
    (∀ c ∈ cases ++ [missingChild],
      fixtureVerdict (c.imports.map (·.2)) c.candidate = some c.reason) := by decide +kernel

/-- A missing translation and a conflict are fixed by the imports alone,
whatever the candidate registers and in either import order. -/
theorem imports_alone (t : Table) :
    verdict [(exposed, selective)] t = some .untranslated ∧
    verdict [(exposed, imports), (bare, selective)] t = some .conflicting ∧
    verdict [(bare, selective), (exposed, imports)] t = some .conflicting := ⟨rfl, rfl, rfl⟩

/-- Each conflicting import is admitted alone beside the registration it
claims, and the second refuses the first one's registration. -/
theorem twins :
    verdict [(exposed, imports)] (client 1) = none ∧
    verdict [(bare, selective)] {whole with destructors := []} = none ∧
    verdict [(bare, selective)] (client 1) = some .changed := by decide +kernel

theorem only_verdict (ds : Pairs) :
    imports.Valid exposed {client 1 with destructors := ds} ∧
      verdict [(exposed, imports)] {client 1 with destructors := ds} = none ↔ ds = [(8, 1)] :=
  preserved_iff.symm.trans (only_registration ds)

/-- Split the admitted unit at its section headers. Both diamonds and
both apps have two local and two public bindings. -/
private def readAdmissionAt (rows : List String) (start size : Nat) (label : String) :
    Option Admission := do
  let head :: block := (rows.drop start).take size | none
  guard (head == "candidate " ++ label)
  let known ← readKnown rows (← read rows)
  let (imports, rest) ← readImports known 3 block
  let "admitted" :: unit :: rest := rest | none
  let (ts, rest) := (rest.dropWhile (tagged "depends")).span (tagged "type")
  let version :: body := rest.drop 4 | none
  let (localRows, publicRows) := body.span (· != "velvalia-ir 1")
  let t ← readTable (version :: localRows)
  let r ← readTable publicRows
  let right ← projection t r (← ts.mapM (readPair "type"))
  return ⟨imports, ← readUnit unit, t, r, right⟩

def readAdmission (rows : List String) : Option Admission :=
  readAdmissionAt rows 387 84 "diamond"

theorem admission_read : readAdmission Capture.rows = some diamond := by decide +kernel

/-- The provider's claim and the re-exported claim translate to the same
stub, so the second repeats the first and the client's one registration
meets both. The client's own publication keeps it. -/
theorem agreed :
    verdict (diamond.imports.map (·.2)) diamond.accepted = none ∧
    expected exposed direct 7 = some (some 0) ∧ expected published through 7 = some (some 0) ∧
    (∀ im ∈ diamond.imports, im.2.2.Selective im.2.1 diamond.accepted) ∧
    Preserved diamond.accepted diamond.reexport diamond.right := by decide +kernel

/-- Parse the second production admission independently, including its import order. -/
theorem app_first_read :
    readAdmissionAt Capture.rows 528 84 "diamond-app-first" = some appFirst := by decide +kernel

theorem app_first_agreed :
    verdict (appFirst.imports.map (·.2)) appFirst.accepted = none := by decide +kernel

theorem unused_read :
    readAdmissionAt Capture.rows 612 72 "unused-provider" = some unusedProvider ∧
    readAdmissionAt Capture.rows 760 73 "unused-plain" = some unusedPlain := by decide +kernel

/-- Within each pair only the registration differs. The two admissions
meet their import claims and preserve them through publication. -/
theorem unused_agreed :
    unusedProvider.accepted.bodies = [self decoy 7 ++ dropCode, self drop 7] ∧
    unusedPlain.accepted.bodies = [self decoy 7 ++ dropCode, self drop 7 ++ dropCode] ∧
    unusedOmitted.candidate = {unusedProvider.accepted with destructors := []} ∧
    unusedAdded.candidate = {unusedPlain.accepted with destructors := [(8, 1)]} ∧
    (∀ a ∈ [unusedProvider, unusedPlain],
      verdict (a.imports.map (·.2)) a.accepted = none ∧
      (∀ im ∈ a.imports, im.2.2.Selective im.2.1 a.accepted) ∧
      Preserved a.accepted a.reexport a.right) := by decide +kernel

end Vva.UnitEffects.OwnerMap.Fixture
