import HttpHeaderIteration

namespace Vva.HttpRejection.HeaderIteration
open Vva.Input Framing

def initial : Saved := ⟨false,none,false,false,none,none,none,false,false⟩

/-- Bind the first header's saved flags, option tags, and input descriptor. -/
private def initialRows := [
  "int 196 0","assign 196 197","variant 198 0","assign 198 199","int 200 0","assign 200 201",
  "int 202 0","assign 202 203","variant 204 0","assign 204 205","variant 206 0","assign 206 207",
  "variant 208 0","assign 208 209","int 210 0","assign 210 211","int 212 0","assign 212 213",
  "read 214 copy 13","assign 214 215","drop 13","loop"]

/-- The successful field body joins with 28 live locals. Retire the current
    name and value, copy the saved suffix to the next head, and retire its
    old descriptor and the name index. No other saved field changes here. -/
private def latch := [
  "drop 289","drop 250","drop 248","read 457 copy 228","drop 215","assign 457 215",
  "unit 458","drop 458","drop 228","unit 459","drop 265","drop 252","drop 459","continue","end"]

private def sameRows (rows : List (List String)) (start : Nat) (pattern : List String) : Bool :=
  ((rows.drop start).take pattern.length) == pattern.map words

private def required (x : Option α) (message : String) : Except String α :=
  match x with | some a => .ok a | none => .error message

private def edges (ops : List StructuredControl.Op) : Bool := Id.run do
  let region := fun lo hi => nameEdges ops ⟨lo,hi⟩
  let start : NameEdges := ⟨[(386,387)],[(408,409)],[]⟩
  let join : NameEdges := ⟨[(1266,1267)],[(1280,409),(1281,409)],[(1280,[409]),(1281,[409])]⟩
  let some outer := region 405 1281 | return false
  return region 387 408 == some start && region 405 628 == some (framingEdges 564) &&
    region 1267 1281 == some join && outer.entries == [(404,405)] && outer.exits == [(498,1282)]

structure Paths where
  line : Path
  split : Path
  empty : Path
  deriving DecidableEq

def knownPaths : Paths := ⟨crlfPath,delimiterPath,FieldCallees.emptyTest⟩

def readPaths (file : List String) (parser : Nat) : Except String Paths := do
  let block ← required (callerBlockAt file parser) "header parser block"
  let (_,body) := block.drop 1 |>.span (fun row => (Bundle.localType row).isSome)
  let rows ← required (body.mapM Bundle.opWords) "header instructions"
  unless sameRows rows 387 initialRows do throw "header initialization"
  unless sameRows rows 1267 latch do throw "header suffix transfer"
  let ops ← required (callerOps block) "header control instructions"
  unless edges ops do throw "header control transfers"
  let sites ← required (nameOperands file block 564) "header operands and status"
  unless sites.viewSlot == 248 && sites.indexSlot == 265 do throw "header name origin"
  let line ← required (helperPath file sites.crlf false) "header line path"
  let split ← required (helperPath file sites.split true) "header split path"
  let empty ← required (emptyPath file sites.emptiness) "header emptiness path"
  return ⟨line,split,empty⟩

structure Certificate (file : List String) (parser : Nat) where
  field : EarlierField.Verified
  selected : EarlierField.audit file parser = .ok field
  paths : readPaths file parser = .ok knownPaths

def audit (file : List String) (parser : Nat) : Except String (Certificate file parser) :=
  match hp : readPaths file parser with
  | .error e => .error e
  | .ok paths =>
    if h : paths = knownPaths then
      match hf : EarlierField.audit file parser with
      | .error e => .error e
      | .ok field => .ok ⟨field,hf,h ▸ hp⟩
    else .error "header helper semantics"

/-- The standard initial saved values and the header loop of the selected
    parser. Whole-file admission and physical live-storage assumptions are
    supplied when using this modeled run at the implementation boundary. -/
theorem Certificate.invalidHeader (v : Certificate file parser) (utf8 : Bytes → Bool)
    (frame : HeaderBytes wire fields) (bad : ∃ line ∈ fields, BadField line)
    (width : wire.length < 2^64) :
    readPaths file parser = .ok knownPaths ∧
    EarlierField.audit file parser = .ok v.field ∧ Rejects v.field utf8 initial wire :=
  ⟨v.paths,v.selected,HeaderIteration.invalidHeader v.field utf8 frame bad width initial⟩

#print axioms Certificate.invalidHeader
end Vva.HttpRejection.HeaderIteration
