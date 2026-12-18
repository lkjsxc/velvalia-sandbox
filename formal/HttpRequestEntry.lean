import HttpRequestEntryMachine

namespace Vva.HttpRejection.RequestEntry
open Vva.Input Framing

private def required (x : Option α) (reason : String) : Except String α :=
  match x with | some v => .ok v | none => .error reason

private def layoutAt (file : List String) (n : Nat) : Option (List String × List String) := do
  let prelude := file.takeWhile (!·.startsWith "fn ")
  let (hdr,atType) ← (prelude.zipIdx.filter (·.1.startsWith "type "))[n]?
  let "type " :: _ :: tail := splitChar '"' hdr | none
  let "" :: tokens := words (String.intercalate "\"" tail) | none
  return (tokens, (prelude.drop (atType+1)).takeWhile (·.startsWith "variant "))

private def optionChild (file : List String) (n : Nat) (mode : String) : Option Nat := do
  let (hdr,alts) ← layoutAt file n
  guard (hdr == ["enum",mode])
  let [["variant","\"None\""],["variant","\"Some\"","\"0\"",child]] := alts.map words | none
  decimal child.toList

private def strView (file : List String) (n : Nat) : Option Unit := do
  let (["ref","shared",str],_) ← layoutAt file n | none
  guard ((← layoutAt file (← decimal str.toList)).1 == ["str"])

private def savedText (file : List String) (ty : Nat) : Option Unit := do
  let text ← optionChild file ty "move"
  let (["struct","move","\"bytes\"",vec],_) ← layoutAt file text | none
  guard ((← layoutAt file (← decimal vec.toList)).1 == ["vec","5"])

private def parameterTypes (file : List String) (allowed : Nat) (wire methods : Nat) : Option Unit := do
  byteView file wire
  strView file methods
  let _ :: rest ← callerBlockAt file allowed | none
  guard ((rest.take 2).mapM Bundle.localType == some [wire,methods])

private def typedEntry (file : List String) (ts : List Nat) (allowed : Nat) : Option Unit := do
  let [wire,methods] := ts.take 2 | none
  parameterTypes file allowed wire methods
  let same (ks : List Nat) (t : Nat) := ks.all fun k => ts[k]? == some t
  guard (same [13,18,20,61,63,215] wire && same [22,65,191,195,197,201,203,211,213] 1 && same [35,78] 4)
  let count ← ts[199]?
  guard (optionChild file count "copy" == some 4)
  let text ← ts[205]?
  guard (same [207,209] text)
  savedText file text

private def transfers (ops : List StructuredControl.Op) : Bool := Id.run do
  let region := fun lo hi => nameEdges ops ⟨lo,hi⟩
  let line : NameEdges := ⟨[(0,1)],[(24,25)],[(3,[4,8]),(7,[20]),(9,[10,17]),(15,[]),(16,[19]),(17,[])]⟩
  let version : NameEdges := ⟨[(216,217)],[(239,240),(239,371)],
    [(225,[226,236]),(235,[239]),(239,[240,371])]⟩
  let accepted : NameEdges := ⟨[(239,371),(370,374)],[(386,387)],[]⟩
  let some rejected := region 240 370 | return false
  return region 1 24 == some line && region 217 239 == some version &&
    rejected.entries == [(239,240)] && rejected.exits == [(370,374)] &&
    region 371 386 == some accepted && region 387 408 == some ⟨[(386,387)],[(408,409)],[]⟩

def readProgram (file : List String) (parser : Nat) : Except String Program := do
  let block ← required (callerBlockAt file parser) "request parser"
  let (decls,body) := (block.drop 1).span (fun l => (Bundle.localType l).isSome)
  let types ← required (decls.mapM Bundle.localType) "request locals"
  let rows ← required (body.mapM Bundle.opWords) "request instructions"
  let ops ← required (callerOps block) "request control instructions"
  let jumps ← required (StructuredControl.edges ops) "request control map"
  unless transfers ops do throw "request entry transfers"
  let sites ← required (nameOperands file block 564) "request and header operands"
  let _ ← required (typedEntry file types sites.allow) "request parameter or saved layouts"
  unless guardFrames rows.toArray do throw "request byte scan frame"
  let _ ← required (requestGuardPaths file block sites.split sites.emptiness sites.classifier)
    "request byte scan paths"
  let (comma,trim,equal) ← required (methodCallees file sites.allow) "allowlist instructions"
  unless equal == sites.methodEq && commaFieldPath file comma == some commaPath do
    throw "allowlist callee identity"
  let _ ← required (auditComparisons file trim equal) "allowlist trim or comparison"
  return ⟨sites,rows.toArray,jumps⟩

structure Certificate (file : List String) (parser : Nat) where
  program : Program
  read : readProgram file parser = .ok program
  paths : qualifies program = true
  header : HeaderIteration.Certificate file parser

def audit (file : List String) (parser : Nat) : Except String (Certificate file parser) :=
  match h : readProgram file parser with
  | .error e => .error e
  | .ok p => do
    if ok : qualifies p = true then return ⟨p,h,ok,← HeaderIteration.audit file parser⟩
    else throw "request entry execution"

inductive VersionPath (version : Bytes) : Bool → Prop where
  | http11 (first : EqualRun version [72,84,84,80,47,49,46,49] true) : VersionPath version true
  | http10 (first : EqualRun version [72,84,84,80,47,49,46,49] false)
      (next : EqualRun version [72,84,84,80,47,49,46,48] true) : VersionPath version false

/-- The request prefix and header loop use the same parser, original wire,
    allowlist byte view and token classifier. The header loop starts at the
    slice actually returned by CRLF. The saved state has empty options and
    all five Boolean fields clear. -/
structure Run (c : Certificate file parser) (utf8 : Bytes → Bool) (line headers methods : Bytes)
    (method target version : Bytes) (v11 head allowed : Bool) : Prop where
  frame : Returns crlfPath (line ++ crlf ++ headers) 0 (.variant 0 (.pair (.view 0 line.length)
    (.view (line.length+2) (line ++ crlf ++ headers).length))) 0
  prefixBytes : viewBytes (line ++ crlf ++ headers) 0 line.length = line
  suffixBytes : viewBytes (line ++ crlf ++ headers) (line.length+2) (line ++ crlf ++ headers).length = headers
  methodsRun : RequestMethods line methods method target version head allowed
  tokens : MethodGuardRun c.header.field.leaves.token.eval method 0
  route : VersionPath version v11
  entry : enters c.program v11 head allowed
  rejection : HeaderIteration.Rejects c.header.field utf8 HeaderIteration.initial
    (viewBytes (line ++ crlf ++ headers) (line.length+2) (line ++ crlf ++ headers).length)

theorem Certificate.invalidHeader (c : Certificate file parser) (utf8 : Bytes → Bool)
    (valid : SupportedLine line) (frame : HeaderBytes headers fields) (bad : ∃ field ∈ fields, BadField field)
    (wireWidth : (line ++ crlf ++ headers).length < 2^64) (methodWidth : methods.length < 2^64) :
    ∃ method target version v11 head allowed, Run c utf8 line headers methods method target version v11 head allowed := by
  have widths := wireWidth
  simp only [List.length_append] at widths
  obtain ⟨method,target,version,head,allowed,_,mr⟩ :=
    supportedMethods valid (by omega) methods methodWidth
  obtain ⟨v11,route⟩ : ∃ v11, VersionPath version v11 := by
    cases mr.selected with
    | http11 h => exact ⟨true,.http11 h⟩
    | http10 h k => exact ⟨false,.http10 h k⟩
  have cut := wireCut line crlf headers
  have suffixBytes : viewBytes (line ++ crlf ++ headers) (line.length+2)
      (line ++ crlf ++ headers).length = headers := cut.2
  obtain ⟨_,_,rejected⟩ := c.header.invalidHeader utf8 frame bad (by omega)
  refine ⟨method,target,version,v11,head,allowed,supportedLine_frame valid headers wireWidth,
    cut.1,suffixBytes,mr,mr.methodGuard _ (c.header.field.leaves.token.tokenOnByte
      c.header.field.leaves.tokenChecked),route,allEntries c.paths v11 head allowed,?_⟩
  rwa [suffixBytes]

#print axioms Certificate.invalidHeader
end Vva.HttpRejection.RequestEntry
