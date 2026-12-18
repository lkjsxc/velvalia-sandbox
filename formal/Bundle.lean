import Input

/-! Parse canonical function blocks without renumbering direct call targets.
    The driver supplies every type and every complete body in file order. -/
namespace Vva.Bundle
open Input

structure Table where
  types : List String
  bodies : List (List String)
  members : List (Nat × List Nat)

/-- The section reader consumes all lines and refuses incomplete functions. -/
private def blocks (closed : List (List String)) (body : List String) :
    List String → Option (List (List String))
  | [] => if body.isEmpty then some closed.reverse else none
  | s :: ss =>
    if s == "endfn" then
      if body.isEmpty then none else blocks (body.reverse :: closed) [] ss
    else if body.isEmpty != ((words s).head? == some "fn") then none
    else blocks closed (s :: body) ss

private def primitivePrefix := ["type \"()\" unit", "type \"bool\" bool", "type \"i32\" int 32 signed",
  "type \"i64\" int 64 signed", "type \"usize\" int 64 unsigned", "type \"u8\" int 8 unsigned",
  "type \"f64\" f64"]

/-- The raw function section in a production-checked file. Clients looking up
    types beyond the primitive prefix must decode the prelude itself. -/
def functionSection (lines : List String) : Option (List String) := do
  let "velvalia-ir 1" :: rest := lines | none
  let (_, rest) := rest.span (fun s => (words s).head? == some "source")
  guard (rest.take primitivePrefix.length == primitivePrefix)
  let (_, bodies) := rest.span fun s =>
    ["type", "variant", "endtype", "seal-members", "destructor"].contains ((words s).headD "")
  pure bodies

/-- Stop at the selected zero-based function ordinal. Whole-file admission is
    the caller's responsibility. The checker never renumbers functions. -/
def functionAt (ordinal : Nat) (rows : List String) : Option (List String) := do
  let header :: rest := rows | none
  guard ((words header).head? == some "fn")
  let (body, "endfn" :: remaining) := rest.span (· != "endfn") | none
  match ordinal with
  | 0 => some (header :: body)
  | n + 1 => functionAt n remaining

def parse (lines : List String) : Option Table := do
  let "velvalia-ir 1" :: rest := lines | none
  let (_, rest) := rest.span (fun s => (words s).head? == some "source")
  let (decls, rest) := rest.span (fun s => [some "type", some "seal-members"].contains (words s).head?)
  let mut types := []
  let mut members := []
  for row in decls do
    match words row with
    | "type" :: _ => types := types ++ [row]
    | "seal-members" :: ty :: slots =>
      let t ← decimal ty.toList
      let fs ← slots.mapM (fun slot => decimal slot.toList)
      guard (types.length == t + 1 && !members.any (·.1 == t) && decide (fs.Pairwise (· < ·)))
      members := members ++ [(t,fs)]
    | _ => none
  guard (types.take primitivePrefix.length == primitivePrefix)
  let bodies ← blocks [] [] rest
  guard (members.all fun (_,slots) => slots.all (· < bodies.length))
  return ⟨types, bodies, members⟩

def memberHeader (row name signature : String) : Bool :=
  let head := (name ++ "$origin_").toList
  match splitChar '"' row with
  | ["fn ",symbol,suffix] => symbol.toList.take head.length == head && suffix == signature
  | _ => false

/-- Canonical type labels may contain spaces, including "&mut t3". -/
def typeWords (line : String) : Option (List String) := do
  let ["type ", _, suffix] := splitChar '"' line | none
  let "" :: tokens := words suffix | none
  return tokens

def localType (line : String) : Option Nat := do
  let ["local", name, ty, mode] := words line | none
  guard (name.toList.head? == some '"' && name.toList.getLast? == some '"')
  guard (mode == "let" || mode == "mut")
  decimal ty.toList

def opWords (line : String) : Option (List String) := do
  let loc :: op := words line | none
  guard (location loc)
  return op

def wordViewForwarder (block : List String) (name : String) (target : Nat) : Bool :=
  match block with
  | header :: tail =>
    let (locals, ops) := tail.span (fun row => (localType row).isSome)
    header == "fn \"" ++ name ++ "\" 1 3" &&
      locals.mapM localType == some [21,21,3] &&
      ops.mapM opWords == some [["read","1","copy","0"],["call","2",toString target,"1"],
        ["drop","0"],["return","2"]]
  | [] => false

end Vva.Bundle
