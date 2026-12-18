import HttpNameControl
import HttpOperandRoles

namespace Vva.HttpRejection
open Vva.Input Operands

/-- Operations from the field operand of the colon split through the first
    status construction. Field zero of the returned tuple supplies the name
    used for the emptiness test and the later name iteration. -/
private def splitPrefix := [
  "read %fieldArg copy %field", "int %colon 58", "call %parts $split %fieldArg %colon",
  "read %namePart copy %parts field 0", "assign %namePart %name",
  "read %valuePart copy %parts field 1", "assign %valuePart %value",
  "read %flagPart copy %parts field 2", "assign %flagPart %found",
  "drop %parts", "drop %field", "read %flag copy %found", "unary %missing \"!\" %flag",
  "if %missing", "int %yes 1", "assign %yes %invalidField", "else",
  "borrow %nameArg shared %name deref", "call %empty $empty %nameArg",
  "assign %empty %invalidField", "end", "if %invalidField", "int %fieldStatus 400",
  "variant %fieldErr 1 %fieldStatus"]

private def beforeName := [
  "return %fieldErr", "unit %deadField", "else", "unit %fieldUnit", "assign %fieldUnit %fieldIf",
  "end", "drop %fieldIf"]

private def scanPrefix := [
  "int %zero 0", "assign %zero %index", "loop", "read %i copy %index",
  "borrow %view shared %name deref", "intrinsic %length \"vec_len\" %view",
  "read %limit copy %length", "binary %inside \"<\" %i %limit", "drop %length",
  "unary %finished \"!\" %inside", "if %finished", "break", "end",
  "read %offset copy %index", "read %byte copy %name deref index %offset",
  "call %good $token %byte", "unary %bad \"!\" %good", "drop %offset", "if %bad",
  "int %status 400", "variant %err 1 %status"]

private def afterDrops := [
  "return %err", "unit %deadName", "else", "unit %accepted", "assign %accepted %nameIf",
  "end", "drop %nameIf", "int %one 1", "read %base copy %index",
  "binary %sum \"+\" %base %one", "assign %sum %index", "unit %statement",
  "drop %statement", "unit %body", "drop %body", "continue", "end"]

/-- Get the header and variants of one type at its file ordinal. Numeric
    ordinals count type declarations only. -/
private def typeRows (file : List String) (ty : Nat) : Option (String × List String) := do
  let (_, start) ← (file.zipIdx.filter (·.1.startsWith "type "))[ty]?
  let header ← file[start]?
  let variants := (file.drop (start + 1)).takeWhile (·.startsWith "variant ")
  return (header, variants)

private def fieldTypes : List String → Option (List Nat)
  | [] => some []
  | label :: ty :: rest => do
    guard (label.startsWith "\"" && label.endsWith "\"")
    return (← decimal ty.toList) :: (← fieldTypes rest)
  | _ => none

/-- Structural cleanup can release byte vectors. Reject custom destructors,
    unknown layouts and ownership cycles. Shared references do not own their
    referents. This audit leaves the runtime's byte-vector free as a premise. -/
private def simpleDrop (file : List String) (destructors : List Nat) : Nat → Nat → Bool
  | 0, _ => false
  | fuel + 1, ty => Id.run do
    if destructors.contains ty then return false
    let some (header, variants) := typeRows file ty | return false
    let "type " :: _ :: tail := splitChar '"' header | return false
    let decl := (words (String.intercalate "\"" tail)).drop 1
    let children : Option (List Nat) := match decl with
      | ["unit"] | ["bool"] | ["int", _, _] | ["ref", "shared", _] => some []
      | ["vec", "5"] => some [5]
      | "struct" :: _ :: fields => fieldTypes fields
      | ["enum", _] => (variants.mapM (fun row => fieldTypes ((words row).drop 2))).map List.flatten
      | _ => none
    return children.any (·.all (simpleDrop file destructors fuel))

structure NameSites where
  crlf : Nat
  split : Nat
  emptiness : Nat
  classifier : Nat
  viewSlot : Nat
  indexSlot : Nat
  allow : Nat
  methodEq : Nat
  resultType : Nat
  errorDrops : List Nat
  deriving Repr

private def scanBindings (code : List (List String)) (init : Nat) :
    Option (Roles × List String) := do
  guard (init ≥ 57)
  let fromSplit := code.drop (init - 57)
  let fromName := code.drop init
  let mut roles ← bindRows [] (fromSplit.take 24) splitPrefix
  let fieldDrops ← dropSlots ((fromSplit.drop 24).take 26)
  roles ← bindRows roles ((fromSplit.drop 50).take 7) beforeName
  roles ← bindRows roles (fromName.take 21) scanPrefix
  let nameDrops ← dropSlots ((fromName.drop 21).take 27)
  roles ← bindRows roles ((fromName.drop 48).take 17) afterDrops
  let index ← roles.lookup "%index"
  let fieldErr ← roles.lookup "%fieldErr"
  let err ← roles.lookup "%err"
  guard (nameDrops == index :: fieldDrops)
  guard (!fieldDrops.contains fieldErr && !nameDrops.contains err)
  return (roles, nameDrops)

def byteView (prelude : List String) (view : Nat) : Option Unit := do
  let (viewHeader, _) ← typeRows prelude view
  let ["ref", "shared", slice] ← Bundle.typeWords viewHeader | none
  let (sliceHeader, _) ← typeRows prelude (← decimal slice.toList)
  guard (Bundle.typeWords sliceHeader == some ["slice", "shared", "5"])

/-- Both split helpers own only primitive values, shared byte views, and
    Copy tuples/results of those values. Validate the tuple order and the
    status type at the actual file ordinals. -/
def framingTypes (file : List String) (view result : Nat) (hasDelimiter : Bool)
    (locals : List Nat) : Option Unit := do
  let prelude := file.takeWhile (!·.startsWith "fn ")
  byteView prelude view
  let (header, variants) ← typeRows prelude result
  let (tuple, extra) ← if hasDelimiter then pure (result, []) else do
    guard (Bundle.typeWords header == some ["enum", "copy"])
    let [ok, err] := variants | none
    let ["variant", "\"Ok\"", "\"0\"", pair] := words ok | none
    let ["variant", "\"Err\"", "\"0\"", payload] := words err | none
    let status ← decimal payload.toList
    let (statusHeader, _) ← typeRows prelude status
    guard (Bundle.typeWords statusHeader == some ["int", "16", "unsigned"])
    pure (← decimal pair.toList, [status])
  let (tupleHeader, _) ← typeRows prelude tuple
  let "type " :: _ :: tail := splitChar '"' tupleHeader | none
  let fields := ["struct", "copy", "\"0\"", toString view, "\"1\"", toString view]
  guard ((words (String.intercalate "\"" tail)).drop 1 ==
    fields ++ (if hasDelimiter then ["\"2\"", "1"] else []))
  let allowed := [0, 1, 4, 5, view, result, tuple] ++ extra
  guard (locals.all allowed.contains)
  for row in prelude do
    if (words row).head? == some "destructor" then
      let ["destructor", ty, _] := words row | none
      guard (!allowed.contains (← decimal ty.toList))

/-- Within a live range, permit retirement on early exits. Ordinary checker
    admission requires the descriptor to remain initialized on every edge that
    reaches its next read. Ignore operation names, data literals and function
    ordinals, which have no local operand. Require canonical numeric operands
    and place selectors throughout the remaining rows. -/
private def retainsView (slot : String) (rows : List (List String)) : Bool := rows.all fun row =>
  if row == ["drop", slot] then true else Id.run do
    let operands := match row with
      | ["text", d, _] | ["int", d, _] => [d]
      | "trap" :: _ => []
      | "call" :: d :: _ :: args => d :: args
      | op :: d :: _ :: args =>
        if ["binary", "unary", "intrinsic"].contains op then d :: args else row.drop 1
      | _ => row.drop 1
    return operands.all fun t =>
      ["copy", "move", "shared", "deref", "field", "variant", "index", "exclusive"].contains t ||
      (t != slot && (decimal t.toList).map toString == some t)

private def fieldCall := [
  "read %initial copy %headers", "assign %initial %fields", "drop %headers", "loop",
  "read %wireArg copy %fields", "call %lineResult $crlf %wireArg",
  "tag-test-place %ok 0 %lineResult", "if %ok", "read %pairValue copy %lineResult variant 0 0",
  "assign %pairValue %linePair", "drop-if %lineResult", "else",
  "tag-test-place %failed 1 %lineResult", "if %failed", "read %code copy %lineResult variant 1 0",
  "variant %lineErr 1 %code", "drop %lineResult"]

private def fieldProjections := [
  "return %lineErr", "else", "trap \"unreachable ? variant\"", "end", "end",
  "read %linePart copy %linePair field 0", "assign %linePart %field",
  "read %restPart copy %linePair field 1", "assign %restPart %rest", "drop %linePair",
  "borrow %fieldView shared %field deref", "call %fieldEmpty $empty %fieldView", "if %fieldEmpty",
  "borrow %restView shared %rest deref"]

private def trailingBytes := [
  "call %restEmpty $empty %restView", "unary %trailing \"!\" %restEmpty", "if %trailing",
  "int %trailingCode 400", "variant %emptyErr 1 %trailingCode"]

private def emptyFieldExit := [
  "return %emptyErr", "unit %afterTrailing", "else", "unit %noTrailing",
  "assign %noTrailing %trailingIf", "end", "drop %trailingIf", "unit %doneValue",
  "assign %doneValue %fieldLoop", "drop %rest", "drop %field", "break", "unit %deadBreak",
  "drop %deadBreak", "unit %deadEmpty", "else", "unit %nonempty", "assign %nonempty %emptyIf",
  "end", "drop %emptyIf"]

private def requestCall := [
  "read %requestWire copy 0", "call %requestLine $crlf %requestWire",
  "tag-test-place %requestOk 0 %requestLine", "if %requestOk",
  "read %requestPairValue copy %requestLine variant 0 0", "assign %requestPairValue %requestPair",
  "drop-if %requestLine", "else", "tag-test-place %requestFailed 1 %requestLine",
  "if %requestFailed", "read %requestCode copy %requestLine variant 1 0",
  "variant %requestErr 1 %requestCode", "drop %requestLine", "drop 1", "drop 0",
  "return %requestErr", "else", "trap \"unreachable ? variant\"", "end", "end",
  "read %requestPrefix copy %requestPair field 0", "assign %requestPrefix %line",
  "read %requestSuffix copy %requestPair field 1", "assign %requestSuffix %headers", "drop %requestPair"]

private def nextField := [
  "read %suffix copy %rest", "drop %fields", "assign %suffix %fields", "unit %assigned",
  "drop %assigned", "drop %rest", "unit %fieldBody", "drop %index", "drop %found",
  "drop %fieldBody", "continue", "end"]

private def fieldCleanups (roles : Roles) (line : List (List String)) : Option Unit := do
  let onError ← dropSlots ((line.drop 17).take 22)
  let trailing ← dropSlots ((line.drop 58).take 24)
  let badField ← dropSlots ((line.drop 126).take 26)
  guard (onError.head? == roles.lookup "%fields" && badField.drop 4 == onError)
  guard ((roles.lookup "%lineErr").any (!onError.contains ·))
  guard ((roles.lookup "%emptyErr").any (!trailing.contains ·))
  guard (trailing == (← roles.lookup "%rest") :: (← roles.lookup "%field") :: onError)

private def fieldLineBindings (roles : Roles) (code : List (List String)) (init : Nat) :
    Option Roles := do
  guard (init ≥ 183)
  let start := init - 159
  let line := code.drop start
  let sections := [(line.take 17, fieldCall), ((line.drop 39).take 14, fieldProjections),
    ((line.drop 53).take 5, trailingBytes), ((line.drop 82).take 20, emptyFieldExit),
    (code.take 25, requestCall), ((line.drop 865).take 12, nextField)]
  let roles ← sections.foldlM (fun slots (rows, pattern) => bindRows slots rows pattern) roles
  fieldCleanups roles line
  guard ((roles.lookup "%headers").any (retainsView · ((code.drop 24).take (start - 24))))
  guard ((roles.lookup "%fields").any (retainsView · ((line.drop 5).take 860)))
  guard ((roles.lookup "%rest").any (retainsView · ((line.drop 53).take 812)))
  return roles

private def requestSplit := [
  "read %lineArg copy %line", "int %space 32", "call %requestParts $split %lineArg %space",
  "read %methodValue copy %requestParts field 0", "assign %methodValue %method",
  "read %afterValue copy %requestParts field 1", "assign %afterValue %afterMethod",
  "read %hasSpaceValue copy %requestParts field 2", "assign %hasSpaceValue %hasSpace",
  "drop %requestParts"]

private def targetSplit := [
  "read %targetArg copy %afterMethod", "int %separator 32", "call %targetParts $split %targetArg %separator",
  "read %targetValue copy %targetParts field 0", "assign %targetValue %target",
  "read %versionValue copy %targetParts field 1", "assign %versionValue %version",
  "read %hasTargetValue copy %targetParts field 2", "assign %hasTargetValue %hasTarget",
  "drop %targetParts"]

/-- Recover both request-line splits and the operands of the allowlist
    call. Reject replacement of a saved descriptor anywhere between its
    producer and use on an admitted path. -/
private def methodBinding (roles : Roles) (code : List (List String)) : Option (Nat × Nat) := do
  let mut r ← bindRows roles ((code.drop 25).take 10) requestSplit
  r ← bindRows r ((code.drop 109).take 10) targetSplit
  r ← bindRows r ((code.drop 217).take 23) [
    "borrow %v11 shared %version deref", "text %http11 \"485454502f312e31\"",
    "slice-borrow %http11Slice shared %http11 deref", "drop %http11",
    "borrow %http11Arg shared %http11Slice deref", "call %is11 $eq %v11 %http11Arg",
    "unary %otherVersion \"!\" %is11", "drop %http11Slice", "if %otherVersion",
    "borrow %v10 shared %version deref", "text %http10 \"485454502f312e30\"",
    "slice-borrow %http10Slice shared %http10 deref", "drop %http10",
    "borrow %http10Arg shared %http10Slice deref", "call %is10 $eq %v10 %http10Arg",
    "unary %other10 \"!\" %is10", "drop %http10Slice", "assign %other10 %unsupported",
    "else", "int %isSupported 0", "assign %isSupported %unsupported", "end", "if %unsupported"]
  r ← bindRows r ((code.drop 371).take 12) [
    "unit %versionOk", "assign %versionOk %versionUnit", "end", "drop %versionUnit",
    "borrow %headMethod shared %method deref", "text %headText \"48454144\"",
    "slice-borrow %headSlice shared %headText deref", "drop %headText",
    "borrow %headArg shared %headSlice deref", "call %isHead $eq %headMethod %headArg",
    "drop %headSlice", "assign %isHead %headFlag"]
  r ← bindRows r ((code.drop 383).take 4) [
    "read %methodArg copy %method", "read %methodsArg copy 1",
    "call %supportedValue $allow %methodArg %methodsArg", "assign %supportedValue %supported"]
  guard (preservesLocal "1" (code.take 384))
  guard (preservesLocal (← r.lookup "%method") ((code.drop 30).take 353))
  guard (preservesLocal (← r.lookup "%afterMethod") ((code.drop 32).take 77))
  guard (preservesLocal (← r.lookup "%version") ((code.drop 116).take 101))
  return (← decimal (← r.lookup "$allow").toList, ← decimal (← r.lookup "$eq").toList)

/-- Match the complete admitted outer search body. Return the targets
    selected by its three calls, in execution order. -/
def methodCallees (file : List String) (target : Nat) : Option (Nat × Nat × Nat) := do
  let header :: rest ← callerBlockAt file target | none
  let "fn" :: _ :: "2" :: "1" :: meta := words header | none
  guard (meta.isEmpty || (meta.length == 2 && meta.head? == some "file" &&
    (meta[1]?.bind (fun s => decimal s.toList)).isSome))
  let (decls, body) := rest.span (fun row => (Bundle.localType row).isSome)
  let ops ← body.mapM Bundle.opWords
  let r ← bindRows [("%method", "0"), ("%methods", "1")] ops [
    "borrow %str shared %methods deref", "intrinsic %asBytes \"str_as_bytes\" %str",
    "assign %asBytes %bytes", "int %zero 0", "assign %zero %start", "loop",
    "read %source copy %bytes", "read %cursor copy %start", "call %parts $comma %source %cursor",
    "read %fieldValue copy %parts field 0", "assign %fieldValue %field",
    "read %nextValue copy %parts field 1", "assign %nextValue %next",
    "read %flagValue copy %parts field 2", "assign %flagValue %found", "drop %parts",
    "borrow %left shared %method deref", "read %toTrim copy %field", "call %trimmed $trim %toTrim",
    "borrow %right shared %trimmed deref", "call %equal $eq %left %right", "drop %trimmed",
    "if %equal", "int %yes 1", "drop %found", "drop %next", "drop %field", "drop %start",
    "drop %bytes", "drop %methods", "drop %method", "return %yes", "unit %deadYes", "else",
    "unit %afterYes", "assign %afterYes %yesJoin", "end", "drop %yesJoin", "drop %field",
    "read %more copy %found", "unary %finished \"!\" %more", "if %finished", "int %no 0",
    "drop %found", "drop %next", "drop %start", "drop %bytes", "drop %methods", "drop %method",
    "return %no", "unit %deadNo", "else", "unit %afterNo", "assign %afterNo %noJoin", "end",
    "drop %noJoin", "read %advance copy %next", "assign %advance %start", "unit %assigned",
    "drop %assigned", "unit %iteration", "drop %found", "drop %next", "drop %iteration",
    "continue", "end", "drop %start", "drop %bytes"]
  let types ← decls.mapM Bundle.localType
  let prelude := file.takeWhile (!·.startsWith "fn ")
  let targets ← ["$comma", "$trim", "$eq"].mapM fun k => do decimal (← r.lookup k).toList
  let [comma, trim, equal] := targets | none
  let ds := (prelude.filter (·.startsWith "destructor "))
  for row in ds do
    let ["destructor", ty, _] := words row | none
    guard (!types.contains (← decimal ty.toList))
  return (comma, trim, equal)

private def statusResult (prelude : List String) (resultTy : Nat) : Option Unit := do
  let (resultHeader, variants) ← typeRows prelude resultTy
  guard (Bundle.typeWords resultHeader == some ["enum", "move"])
  let [ok, err] := variants | none
  let ["variant", "\"Ok\"", "\"0\"", _] := words ok | none
  let ["variant", "\"Err\"", "\"0\"", payload] := words err | none
  let statusTy ← decimal payload.toList
  let (statusHeader, _) ← typeRows prelude statusTy
  guard (Bundle.typeWords statusHeader == some ["int", "16", "unsigned"])

private def checkScanTypes (prelude : List String) (locals : List Nat)
    (roles : Roles) (resultTy : Nat) : Option Unit := do
  let ty (key : String) := (roles.lookup key).bind (typeOf locals)
  byteView prelude (← ty "%name")
  guard (ty "%index" == some 4 && ty "%byte" == some 5 && ty "%good" == some 1)
  statusResult prelude resultTy
  guard (ty "%err" == some resultTy && ty "%fieldErr" == some resultTy)

private def callerResult (header : String) : Option Nat := do
  let "fn" :: _ :: "2" :: result :: _ := words header | none
  decimal result.toList

private def boundSites (roles : Roles) (drops : List String) (resultTy : Nat) (method : Nat × Nat) :
    Option NameSites := do
  let ordinal (key : String) := (roles.lookup key).bind (fun s => decimal s.toList)
  return ⟨← ordinal "$crlf", ← ordinal "$split", ← ordinal "$empty", ← ordinal "$token", ← ordinal "%name",
    ← ordinal "%index", method.1, method.2, resultTy, ← drops.mapM (fun s => decimal s.toList)⟩

/-- Consume every instruction from the field load through the scan backedge.
    Full-caller edges, the split helper's first-delimiter semantics and the
    machine execution of cleanup are separate obligations. -/
def nameOperands (file block : List String) (init : Nat) : Option NameSites := do
  let resultTy ← block.head?.bind callerResult
  let (decls, body) := block.drop 1 |>.span (fun row => (Bundle.localType row).isSome)
  let locals ← decls.mapM Bundle.localType
  let code ← body.mapM Bundle.opWords
  let (roles, drops) ← scanBindings code init
  let roles ← fieldLineBindings roles code init
  let prelude := file.takeWhile (!·.startsWith "fn ")
  checkScanTypes prelude locals roles resultTy
  let dropTypes ← drops.mapM (typeOf locals)
  let destructors ← (prelude.filter (fun row => (words row).head? == some "destructor")).mapM
    fun row => do
      let ["destructor", ty, fn] := words row | none
      let _ ← decimal fn.toList
      decimal ty.toList
  guard (dropTypes.eraseDups.all (simpleDrop prelude destructors prelude.length))
  boundSites roles drops resultTy (← methodBinding roles code)

/-- Extend the whole-caller entry/exit audit to the split and pre-scan
    guard. Number the guard transfers from the field load. -/
def fieldNameEdges (init : Nat) : NameEdges :=
  let start := init - 57
  let scan := splitNameEdges init
  { scan with entries := [(start - 1, start)], transfers := [
    (start + 13, [start + 14, start + 17]),
    (start + 16, [start + 21]),
    (start + 21, [start + 22, start + 53]),
    (start + 50, []),
    (start + 52, [start + 56])] ++ scan.transfers }


/-- Check the two incoming backedges from the entire parser, all error and
    empty-field exits, and the first read of the verified returned field. -/
def framingEdges (init : Nat) : NameEdges :=
  let start := init - 159
  let name := fieldNameEdges init
  { entries := [(start - 1, start), (start + 875, start + 4), (start + 876, start + 4)]
    exits := [(start + 93, start + 877)] ++ name.exits
    transfers := [
      (start + 7, [start + 8, start + 12]), (start + 11, [start + 44]),
      (start + 13, [start + 14, start + 41]), (start + 39, []), (start + 40, [start + 43]),
      (start + 41, []), (start + 51, [start + 52, start + 98]),
      (start + 55, [start + 56, start + 85]), (start + 82, []), (start + 84, [start + 88]),
      (start + 93, [start + 877]), (start + 97, [start + 101])] ++ name.transfers }

end Vva.HttpRejection
