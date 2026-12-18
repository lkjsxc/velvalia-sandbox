import PinnedInventory

/-!
Independent layouts for the measurements in PinnedInventory.
These describe the spellings in the specimens. The full velvalia IR grammar
also admits other layouts (see src/ir_text.vva, read). The runner checks the
controls with the stored checker. Stable input, faithful quotation and hashing,
the checker, and authority for the expected principal and digest remain external.
-/
namespace Vva.UnitEffects.Framing
open Coverage Pinned.Fixture

structure Function where
  name : String
  result : Nat
  mutableParam : Bool
  bound : Option (String × Row)
  locals : List (String × Nat)
  code : List String

def Function.declarations (f : Function) :=
  ["fn \"" ++ f.name ++ "\" 1 " ++ toString f.result] ++
    (f.bound.toList.map fun b => "authority " ++ b.1) ++
    f.locals.zipIdx.map fun ((name, ty), i) =>
      "local \"" ++ name ++ "\" " ++ toString ty ++
        (if f.mutableParam && i == 0 then " mut" else " let")

def Function.body (f : Function) := f.declarations ++ f.code
def Function.closed (f : Function) := f.body ++ ["endfn"]
def Function.block (f : Function) : Block String :=
  ⟨f.name, f.result, f.bound.map Prod.snd, f.locals.map Prod.snd, f.code⟩

structure Layout where
  origin : String
  types : List String
  functions : List Function

def typeRows (row : String) := Input.splitChar '\n' row

def Layout.preludeRows (l : Layout) :=
  ["velvalia-ir 1", l.origin] ++ (l.types.map typeRows).flatten

def Layout.rows (l : Layout) := l.preludeRows ++ l.functions.flatMap Function.closed
def render (rows : List String) := String.join (rows.map (· ++ "\n"))

/-- The same full text splits back into the specified rows. The table retains
all types, no member declarations, and exactly the bodies between delimiters.
The instruction reader separates the named locals from the code in each one. -/
def Measured (pin : UnitKey) (l : Layout) : Prop :=
  Pinned.checkedText pin = some (render l.rows) ∧ linesOf (render l.rows) = l.rows ∧
  readTable l.rows = some ⟨l.types, l.functions.map Function.body, []⟩ ∧
  readBodies l.rows = some (l.functions.map Function.block)

private def baseTypes :=
  ["type \"()\" unit", "type \"bool\" bool", "type \"i32\" int 32 signed",
   "type \"i64\" int 64 signed", "type \"usize\" int 64 unsigned",
   "type \"u8\" int 8 unsigned", "type \"f64\" f64", "type \"File\" file"]

def direct : Layout :=
  let locals := [("owned", 7), ("done", 0)]
  ⟨"source \"direct.vva\"", baseTypes,
    [⟨"provider::release", 0, false, some ("@0/7:3 file_close", Resource.labels .file), locals,
      ["@8 drop 0", "@9 unit 1", "@10 return 1"]⟩,
     ⟨"app::close", 0, false, some ("@0/17:2 file_close", Resource.labels .file), locals,
      ["@18 call 1 0 0", "@19 return 1"]⟩]⟩

def field : Layout :=
  ⟨"source \"field-drop.vva\"", baseTypes ++ ["type \"ReadFile\" read_file",
    "type \"Handles\" struct move \"left\" 7 \"right\" 7 \"input\" 8"],
    [⟨"release", 0, false, some ("@0/7:3 \"file_close\"", Resource.labels .file),
      [("handles", 9), ("done", 0)],
      ["@11:1 unit 1", "@12:1 drop 0 field 1", "@13:1 drop 0", "@14:1 return 1"]⟩]⟩

-- All three bodies have the same signature, instructions and empty raw
-- effects. The text and the expected semantic rows are independent inputs.
def optional : Layout :=
  let locals := [("arg", 0)]
  let wide : Row := [.close "file_close" (by decide), .hostOp "file_read" (by decide)]
  ⟨"source \"optional-ceilings.vva\"", baseTypes.take 7,
    [⟨"unbounded", 0, false, none, locals, ["@1:1 return 0"]⟩,
     ⟨"pure", 0, false, some ("@0/2:1", []), locals, ["@2:1 return 0"]⟩,
     ⟨"wide", 0, false, some ("@0/3:1 \"file_read\" file_close file_read", wide), locals, ["@3:1 return 0"]⟩]⟩

set_option maxRecDepth 4096 in
theorem originals : Measured directPin direct ∧ Measured fieldPin field := by
  exact ⟨⟨pins.1, rfl, rfl, rfl⟩, ⟨pins.2, rfl, rfl, rfl⟩⟩

set_option maxRecDepth 4096 in
theorem optional_measured : Measured optionalPin optional := by
  exact ⟨by decide +kernel, rfl, rfl, rfl⟩

variable {l : Layout} {pin : UnitKey} {text : String} {i j : Nat} {f : Function}
  {row : String} {c : Inventory} {cs : List FieldDrop.Claim} {g : Graph} {a : Assignment}

/-- Count all preceding sections and complete functions, including each endfn.
File row, function index and instruction ordinal are all zero-based. -/
def Layout.beforeCode (l : Layout) (i : Nat) (f : Function) :=
  l.preludeRows ++ (l.functions.take i).flatMap Function.closed ++ f.declarations

/-- A type slot may span several physical rows. The header and origin
occupy two rows, then each preceding declaration contributes its full width. -/
def TypeAt (lines types : List String) (i : Nat) (row : String) : Prop :=
  ∀ j line, (typeRows row)[j]? = some line →
    lines[FieldDrop.offset (types.map typeRows) i j + 2]? = some line

theorem type_row (pos : l.types[i]? = some row) : TypeAt l.rows l.types i row := by
  intro j line field
  have parent : (l.types.map typeRows)[i]? = some (typeRows row) := by
    rw [List.getElem?_map, pos]; rfl
  have slot := FieldDrop.flatten_slot parent field
  obtain ⟨inside, _⟩ := List.getElem?_eq_some_iff.mp slot
  rw [Layout.rows, Layout.preludeRows, List.append_assoc]
  change ((l.types.map typeRows).flatten ++ l.functions.flatMap Function.closed)[
    FieldDrop.offset (l.types.map typeRows) i j]? = some line
  rw [List.getElem?_append_left inside]
  exact slot

theorem code_row (fn : l.functions[i]? = some f) (op : f.code[j]? = some row) :
    l.rows[(l.beforeCode i f).length + j]? = some row := by
  have split := (List.take_append_drop i l.functions).symm
  rw [List.drop_eq_getElem?_toList_append, fn] at split
  have rows : l.rows = l.beforeCode i f ++
      (f.code ++ "endfn" :: (l.functions.drop (i + 1)).flatMap Function.closed) := by
    unfold Layout.rows
    rw [congrArg (List.flatMap Function.closed) split, List.flatMap_append]
    simp only [Option.toList, List.singleton_append, List.flatMap_cons, Function.closed,
      Function.body, Layout.beforeCode, List.append_assoc]
  obtain ⟨inRange, _⟩ := List.getElem?_eq_some_iff.mp op
  rw [rows, List.getElem?_append_right (Nat.le_add_right _ _), Nat.add_sub_cancel_left,
    List.getElem?_append_left inRange]
  exact op

/-- Acceptance for a measured layout fixes the complete table and covers
every instruction, including those without effects. The candidate supplies
neither the layout nor any offsets. -/
theorem accepted (m : Measured pin l) (h : Pinned.check pin text c cs g a = some true) :
    text = render l.rows ∧ linesOf text = l.rows ∧
    readTable (linesOf text) = some ⟨l.types, l.functions.map Function.body, []⟩ ∧
    c.bodies.length = l.functions.length ∧
    ∀ i f, l.functions[i]? = some f → ∃ d, c.bodies[i]? = some d ∧
      d.name = f.name ∧ d.result = f.result ∧ d.declared = f.bound.map Prod.snd ∧
      d.locals = f.locals.map Prod.snd ∧ d.code.length = f.code.length ∧
      ∀ j row, f.code[j]? = some row →
        (linesOf text)[(l.beforeCode i f).length + j]? = some row ∧
        ∃ op, d.code[j]? = some (op, j) ∧ parseLine (l.functions.map Function.name) row = some op := by
  obtain ⟨bound, _, ⟨raw, parsed, count, covered⟩, _⟩ := Pinned.accepted h
  obtain ⟨known, rows, table, read⟩ := m
  have same := Option.some.inj (bound.symm.trans known)
  rw [← same] at rows
  rw [rows, read] at parsed
  cases Option.some.inj parsed
  refine ⟨same, rows, by rw [rows]; exact table, count.trans (List.length_map ..), ?_⟩
  intro i f fn
  obtain ⟨d, pos, name, result, declared, locals, size, code⟩ :=
    covered i f.block (by rw [List.getElem?_map, fn]; rfl)
  refine ⟨d, pos, name, result, declared, locals, size, ?_⟩
  intro j row op
  refine ⟨by rw [rows]; exact code_row fn op, ?_⟩
  simpa only [List.map_map, Function.comp_def, Function.block] using code j row op

namespace Controls

-- The runner writes exactly these rows to the stored checker. The expectations
-- here concern only readBodies and coverage against the original inventory.
structure Probe where
  label : String
  rows : List String
  bodies : Option Nat
  covered : Bool

def lostQuote (l : Layout) := l.rows.set 1 (String.mk l.origin.toList.dropLast)

def probes (l : Layout) : List Probe :=
  match l.functions with
  | f@⟨_, _, _, some (bound, _), _, _⟩ :: fs =>
    let n := fs.length + 1
    let start := l.preludeRows.length
    let src := l.origin
    let extra := { f with name := "extra" }
    let edit := fun ops => l.rows.set (start + 1) ("authority @0/7:3" ++ ops)
    [⟨"no-header", l.rows.tail, none, false⟩,
     ⟨"two-headers", "velvalia-ir 1" :: l.rows, none, false⟩,
     ⟨"no-source", l.rows.eraseIdx 1, some n, true⟩,
     ⟨"two-sources", l.rows.insertIdx 1 src, some n, true⟩,
     ⟨"late-source", l.rows ++ [src], none, false⟩,
     ⟨"lost-quote", lostQuote l, some n, true⟩,
     ⟨"no-types", l.rows.take 2 ++ l.rows.drop start, none, false⟩,
     ⟨"twice-types", l.preludeRows ++ l.rows.drop 2, some n, true⟩,
     ⟨"late-types", l.rows ++ l.types, none, false⟩,
     ⟨"no-bound", l.rows.eraseIdx (start + 1), some n, false⟩,
     ⟨"empty-bound", edit "", some n, false⟩,
     ⟨"changed-bound", edit " file_read", some n, false⟩,
     ⟨"wide-bound", edit " file_read file_close", some n, false⟩,
     ⟨"repeat-op", edit " file_close \"file_close\"", some n, true⟩,
     ⟨"nonhost-bound", edit " str_len", none, false⟩,
     ⟨"two-bounds", l.rows.insertIdx (start + 1) ("authority " ++ bound), none, false⟩,
     ⟨"no-bodies", l.preludeRows, some 0, false⟩,
     ⟨"repeat-body", l.rows ++ f.closed, some (n + 1), false⟩,
     ⟨"extra-body", l.rows ++ extra.closed, some (n + 1), false⟩,
     ⟨"no-end", l.rows.dropLast, none, false⟩,
     ⟨"two-ends", l.rows ++ ["endfn"], none, false⟩,
     ⟨"late-op", l.rows ++ ["@1 return 1"], none, false⟩] ++
    if fs.isEmpty then [] else
      [⟨"joined", l.rows.eraseIdx (start + f.body.length), none, false⟩]
  | _ => []

def agrees (pin : UnitKey) (c : Inventory) (p : Probe) : Bool :=
  let text := render p.rows
  let lines := linesOf text
  lines == p.rows && Pinned.checkedText pin != some text &&
    (readBodies lines).map List.length == p.bodies &&
    (gate pin lines c (fun _ => true)).isSome == p.covered

theorem sections :
    (probes direct).length = 23 ∧ (probes direct).all (agrees directPin Fixture.direct) = true ∧
    (probes field).length = 22 ∧ (probes field).all (agrees fieldPin Fixture.field) = true := by
  decide +kernel

theorem refused {p : Probe} (changed : p ∈ probes direct ∧ pin = directPin ∨
      p ∈ probes field ∧ pin = fieldPin) :
    Pinned.check pin (render p.rows) c cs g a = none := by
  have test : ∃ original, agrees pin original p = true := by
    rcases changed with ⟨present, rfl⟩ | ⟨present, rfl⟩
    · exact ⟨_, List.all_eq_true.mp sections.2.1 p present⟩
    · exact ⟨_, List.all_eq_true.mp sections.2.2.2 p present⟩
  obtain ⟨_, result⟩ := test
  simp only [agrees, Bool.and_eq_true, bne_iff_ne] at result
  exact if_neg result.1.1.2

-- Deleting the optional source row is legal. Deleting just its closing
-- quote is a text error. Both pass even the typed comparison below the pin.
theorem source_edits :
    let graph := Direct.Fixture.fixture Direct.Fixture.release
    let passes := fun lines => gate directPin lines Fixture.direct (compareSites lines [] graph)
    passes (direct.rows.eraseIdx 1) = some true ∧ passes (lostQuote direct) = some true ∧
    checkEffects graph Direct.Fixture.rows = true := by
  decide +kernel

end Controls
end Vva.UnitEffects.Framing
