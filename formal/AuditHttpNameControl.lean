import HttpFieldValuePaths
import HttpMethodPaths
import HttpRequestPaths

open Vva.HttpRejection

def main (args : List String) : IO Unit := do
  let [path, caller, init] := args |
    throw (IO.userError "expected IR file, caller index and loop initializer PC")
  let (some caller, some init) := (caller.toNat?, init.toNat?) |
    throw (IO.userError "invalid loop location")
  let text ← IO.FS.readFile path
  let "" :: rev := (text.splitOn "\n").reverse |
    throw (IO.userError "unterminated IR file")
  let file := rev.reverse
  let some block := callerBlockAt file caller | throw (IO.userError "missing caller")
  let some ops := callerOps block |
    throw (IO.userError "caller control projection refused")
  let some observed := nameEdges ops ⟨init, init + 64⟩ |
    throw (IO.userError "caller control graph or name loop region refused")
  IO.println (reprStr observed)
  unless observed = splitNameEdges init do
    throw (IO.userError "name-loop control edges changed")
  let some expanded := nameEdges ops ⟨init - 57, init + 64⟩ |
    throw (IO.userError "field-to-name graph refused")
  unless expanded = fieldNameEdges init do
    throw (IO.userError s!"field-to-name edges changed {reprStr expanded}")
  let start := init - 159
  let some framing := nameEdges ops ⟨start, init + 64⟩ |
    throw (IO.userError "framing graph refused")
  unless framing = framingEdges init do
    throw (IO.userError s!"framing edges changed {reprStr framing}")
  let region := fun lo hi => nameEdges ops ⟨lo, hi⟩
  let some request := region 1 24 | throw (IO.userError "request line graph refused")
  unless request.entries == [(0, 1)] && request.exits == [(24, 25)] &&
      request.transfers == [(3, [4, 8]), (7, [20]), (9, [10, 17]), (15, []),
        (16, [19]), (17, [])] do
    throw (IO.userError "request line transfers changed")
  let some preamble := region 25 (start - 1) | throw (IO.userError "request prefix graph refused")
  unless preamble.entries == [(24, 25)] && preamble.exits == [(start - 1, start)] do
    throw (IO.userError "request prefix entry or exit changed")
  let some outer := region start (start + 876) | throw (IO.userError "field loop graph refused")
  unless outer.entries == [(start - 1, start)] && outer.exits == [(start + 93, start + 877)] do
    throw (IO.userError "field loop entry or exit changed")
  let some advance := region (start + 865) (start + 876) | throw (IO.userError "suffix graph refused")
  unless advance == ⟨[(start + 864, start + 865)], [(start + 875, start + 4), (start + 876, start + 4)],
      [(start + 875, [start + 4]), (start + 876, [start + 4])]⟩ do
    throw (IO.userError "field suffix transfers changed")
  let some sites := nameOperands file block init |
    throw (IO.userError "field-to-name operands or error cleanup refused")
  IO.println (reprStr sites)
  unless Framing.helperPath file sites.split true == some Framing.delimiterPath do
    throw (IO.userError "selected first-delimiter path refused")
  unless Framing.helperPath file sites.crlf false == some Framing.crlfPath do
    throw (IO.userError "selected CRLF path refused")
  unless Framing.emptyPath file sites.emptiness ==
      some (.returned (.binary "\"==\"" (.len .bytes) (.lit 0))) do
    throw (IO.userError "selected emptiness path refused")
  IO.println s!"framing paths accepted for split {sites.split}, CRLF {sites.crlf}"
  unless (Framing.requestGuardPaths file block sites.split sites.emptiness sites.classifier).isSome do
    throw (IO.userError "request byte guard paths refused")
  IO.println s!"request byte guards accepted with classifier {sites.classifier} at instruction 77"
  let some (comma, trim, equal) := methodCallees file sites.allow |
    throw (IO.userError "method search operands or backedge refused")
  unless equal == sites.methodEq do
    throw (IO.userError "request-line and method comparison targets differ")
  let some version := region 217 239 | throw (IO.userError "version selection graph refused")
  unless version.entries == [(216, 217)] && version.exits == [(239, 240), (239, 371)] &&
      version.transfers == [(225, [226, 236]), (235, [239]), (239, [240, 371])] do
    throw (IO.userError "version selection edges changed")
  let some accepted := region 371 386 | throw (IO.userError "accepted version graph refused")
  unless accepted.entries == [(239, 371), (370, 374)] && accepted.exits == [(386, 387)] &&
      accepted.transfers.isEmpty do
    throw (IO.userError "supported version entry or method call changed")
  unless Framing.commaFieldPath file comma == some Framing.commaPath do
    throw (IO.userError "selected comma-field path refused")
  IO.println s!"method search {sites.allow} accepted with comma {comma}, trim {trim}, equality {equal}"
  let some space := Framing.auditComparisons file trim equal |
    throw (IO.userError "selected trim or byte comparison path refused")
  IO.println s!"selected trim and equality paths accepted with whitespace {space}"
  let some validator := Framing.fieldValueAudit file block init sites.split trim sites.resultType sites.errorDrops |
    throw (IO.userError "field value path refused")
  IO.println s!"field value checked in callee {validator}, after trim {trim}"
