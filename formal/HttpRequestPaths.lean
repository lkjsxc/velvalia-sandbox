import HttpOperandRoles
import HttpFramingPaths
import HttpRequestSteps

namespace Vva.HttpRejection.Framing
open Vva.Input Operands

private structure GuardSlots where
  view : String
  index : String

/-- Bind the successful nonempty test and initialization to fields zero and
    two of the same numeric space split. The graph check below accounts for
    the skipped error arms and all edges entering these instruction windows. -/
private def guardSlots (rows : List (List String)) (types : List Nat)
    (file : List String) (split empty atSplit atTest afterError : Nat) : Option GuardSlots := do
  let roles ← bindRows [("$split", toString split), ("$empty", toString empty)]
    ((rows.drop atSplit).take 10) [
      "read %arg copy %source", "int %space 32", "call %parts $split %arg %space",
      "read %first copy %parts field 0", "assign %first %view",
      "read %second copy %parts field 1", "assign %second %suffix",
      "read %third copy %parts field 2", "assign %third %found", "drop %parts"]
  let roles ← bindRows roles ((rows.drop atTest).take 11) [
    "read %flag copy %found", "unary %missing \"!\" %flag", "if %missing", "int %yes 1",
    "assign %yes %bad", "else", "borrow %span shared %view deref", "call %vacant $empty %span",
    "assign %vacant %bad", "end", "if %bad"]
  let roles ← bindRows roles ((rows.drop afterError).take 7) [
    "unit %ok", "assign %ok %join", "end", "drop %join",
    "int %zero 0", "assign %zero %index", "loop"]
  if atTest > atSplit + 10 then
    guard ((bindRows roles ((rows.drop (atSplit + 10)).take (atTest - atSplit - 10)) ["drop %source"]).isSome)
  let slotType (key : String) := do types[← decimal (← roles.lookup key).toList]?
  byteView (file.takeWhile (!·.startsWith "fn ")) (← slotType "%view")
  for (key, ty) in [("%found", 1), ("%vacant", 1), ("%join", 0), ("%index", 4)] do
    guard (slotType key == some ty)
  return ⟨← roles.lookup "%view", ← roles.lookup "%index"⟩

private def requestEdges : NameEdges :=
  ⟨[(24, 25)], [(216, 217)], [(38, [39, 42]), (41, [46]), (46, [47, 58]), (55, []),
    (57, [61]), (72, [73, 75]), (73, [107]), (80, [81, 93]), (90, []), (92, [96]),
    (105, [65]), (106, [65]), (121, [122, 125]), (124, [129]), (129, [130, 145]),
    (142, []), (144, [148]), (159, [160, 162]), (160, [215]), (170, [171, 174]),
    (173, [181]), (182, [183, 200]), (197, []), (199, [203]), (213, [152]), (214, [152])]⟩

private def withState (expected : Slots) (path : Path) (s : Slots) : Option Path := do
  guard (s.length == expected.length && expected.all fun (key, value) => s.lookup key == some value)
  return path

private def failed (_ : Slots) : Option Path := some invalidGuard

private def methodPaths (code : Array (List String)) (jumps : List (Nat × Nat))
    (method : GuardSlots) (classifier : Nat) : Option Unit := do
  let ["call", result, callee, byte] ← code[77]? | none
  guard (callee == toString classifier)
  let ["drop", offset] ← code[79]? | none
  let mt : Slots := [(method.view, .bytes)]
  let mh := (method.index, Value.index) :: mt
  let cutLoad := fun pc =>
    if pc == 77 then some (withState ((byte, here) :: (offset, .index) :: mh) (.returned here))
    else if pc == 109 then some (withState mh acceptedGuard)
    else none
  guard (trace {head := 65, cut := cutLoad} code jumps mt method.index
    48 65 mh == some methodLoadPath)
  let response := Value.binary "\"==\"" .parameter (.lit 1)
  let cutAnswer := fun pc => if pc == 81 then some failed else none
  guard (trace {head := 65, cut := cutAnswer} code jumps mt method.index
    32 78 ((result, response) :: (offset, .index) :: mh) == some methodResumePath)

private def targetPath (code : Array (List String)) (jumps : List (Nat × Nat))
    (target : GuardSlots) : Option Unit := do
  let tt : Slots := [(target.view, .bytes)]
  let th := (target.index, Value.index) :: tt
  let cutTarget := fun pc =>
    if pc == 171 || pc == 183 then some failed
    else if pc == 217 then some (withState th acceptedGuard)
    else none
  guard (trace {head := 152, cut := cutTarget} code jumps tt target.index
    80 152 th == some targetGuardPath)

/-- Match all transfers from the first split through both backedges and
    the exit to the version test. On a supported path each symbolic trace
    checks all instructions up to its next cut. Admission supplies live
    shared views and the selected classifier supplies the call result. -/
def requestGuardPaths (file block : List String) (split empty classifier : Nat) : Option Unit := do
  let (decls, body) := block.drop 1 |>.span (fun row => (Bundle.localType row).isSome)
  let types ← decls.mapM Bundle.localType
  let rows ← body.mapM Bundle.opWords
  let ops ← rows.mapM controlOp
  guard (nameEdges ops ⟨25, 216⟩ == some requestEdges)
  let jumps ← StructuredControl.edges ops
  let method ← guardSlots rows types file split empty 25 36 58
  let target ← guardSlots rows types file split empty 109 119 145
  methodPaths rows.toArray jumps method classifier
  targetPath rows.toArray jumps target

end Vva.HttpRejection.Framing
