import HttpNameControl
import HttpOperandRoles

namespace Vva.HttpRejection.Connection
open Vva.Input Operands

private def optionLoop : List String :=
  (r#"int 1 0
assign 1 2
int 3 0
assign 3 4
int 5 0
assign 5 6
loop
read 8 copy 0
read 9 copy 6
call 10 $comma 8 9
read 11 copy 10 field 0
assign 11 12
read 13 copy 10 field 1
assign 13 14
read 15 copy 10 field 2
assign 15 16
drop 10
read 17 copy 12
call 18 $trim 17
assign 18 19
read 20 copy 19
call 21 $tokens 20
unary 22 "!" 21
if 22
int 23 400
variant 24 1 23
drop 19
drop 16
drop 14
drop 12
drop 6
drop 4
drop 2
drop 0
return 24
unit 25
else
unit 27
assign 27 26
end
drop 26
read 28 copy 2
if 28
int 30 1
assign 30 29
else
read 31 copy 19
text 32 "636c6f7365"
slice-borrow 33 shared 32 deref
drop 32
call 34 $same 31 33
assign 34 29
end
assign 29 2
unit 35
drop 35
read 36 copy 4
if 36
int 38 1
assign 38 37
else
read 39 copy 19
text 40 "6b6565702d616c697665"
slice-borrow 41 shared 40 deref
drop 40
call 42 $same 39 41
assign 42 37
end
assign 37 4
unit 43
drop 43
drop 19
drop 12
read 44 copy 16
unary 45 "!" 44
if 45
read 46 copy 2
read 47 copy 4
struct 48 46 47
variant 49 0 48
drop 16
drop 14
drop 6
drop 4
drop 2
drop 0
return 49
unit 50
else
unit 52
assign 52 51
end
drop 51
read 53 copy 14
assign 53 6
unit 54
drop 54
unit 55
drop 16
drop 14
drop 55
continue
end
drop 6
drop 4
drop 2"#).splitOn "\n"

private def allTokens : List String :=
  (r#"int 1 0
assign 1 2
loop
read 3 copy 2
borrow 4 shared 0 deref
intrinsic 5 "vec_len" 4
read 6 copy 5
binary 7 "<" 3 6
drop 5
unary 8 "!" 7
if 8
break
end
read 9 copy 2
read 10 copy 0 deref index 9
call 11 $classifier 10
unary 12 "!" 11
drop 9
if 12
int 13 0
drop 2
drop 0
return 13
unit 14
else
unit 16
assign 16 15
end
drop 15
int 17 1
read 18 copy 2
binary 19 "+" 18 17
assign 19 2
unit 20
drop 20
unit 21
drop 21
continue
end
unit 22
drop 22
int 23 1
drop 2
drop 0
return 23"#).splitOn "\n"

private def sameBytes : List String :=
  (r#"borrow 2 shared 0 deref
intrinsic 3 "vec_len" 2
read 4 copy 3
borrow 5 shared 1 deref
intrinsic 6 "vec_len" 5
read 7 copy 6
binary 8 "!=" 4 7
drop 6
drop 3
if 8
int 9 0
drop 1
drop 0
return 9
unit 10
else
unit 12
assign 12 11
end
drop 11
int 13 0
assign 13 14
loop
read 15 copy 14
borrow 16 shared 0 deref
intrinsic 17 "vec_len" 16
read 18 copy 17
binary 19 "<" 15 18
drop 17
unary 20 "!" 19
if 20
break
end
read 21 copy 14
read 22 copy 0 deref index 21
call 23 $lower 22
read 24 copy 23
read 25 copy 14
read 26 copy 1 deref index 25
binary 27 "!=" 24 26
drop 25
drop 23
drop 21
if 27
int 28 0
drop 14
drop 1
drop 0
return 28
unit 29
else
unit 31
assign 31 30
end
drop 30
int 32 1
read 33 copy 14
binary 34 "+" 33 32
assign 34 14
unit 35
drop 35
unit 36
drop 36
continue
end
unit 37
drop 37
int 38 1
drop 14
drop 1
drop 0
return 38"#).splitOn "\n"

private def lowerByte : List String :=
  (r#"read 1 copy 0
int 2 65
read 3 copy 2
binary 4 ">=" 1 3
if 4
read 6 copy 0
int 7 90
read 8 copy 7
binary 9 "<=" 6 8
assign 9 5
drop 7
else
int 10 0
assign 10 5
end
drop 2
if 5
read 11 copy 0
int 12 97
int 13 65
binary 14 "^" 12 13
binary 15 "|" 11 14
assign 15 16
else
read 17 copy 0
assign 17 16
end
drop 0
return 16"#).splitOn "\n"

private def optionTypes : String :=
  "V 1 1 1 1 4 4 R V 4 C V V 4 4 1 1 V V V V 1 1 9 R 0 0 0 1 1 1 V A V 1 0 1 1 1 V " ++
  "B V 1 0 1 1 1 1 P R 0 0 0 4 0 0"

private def tokenTypes : String :=
  "V 4 4 4 V 4 4 1 1 4 5 1 1 1 0 0 0 4 4 4 0 0 0 1"

private def sameTypes : String :=
  "V V V 4 4 V 4 4 1 1 0 0 0 4 4 4 V 4 4 1 1 4 5 5 5 4 5 1 1 0 0 0 4 4 4 0 0 0 1"

private def lowerTypes : String :=
  "5 5 5 5 1 1 5 5 5 1 1 5 5 5 5 5 5 5"

private structure Body where
  result : Nat
  locals : List Nat
  roles : Roles

private def body (file : List String) (target arity : Nat) (rows : List String) : Option Body := do
  let hdr :: rest ← callerBlockAt file target | none
  let "fn" :: _ :: args :: ret :: metadata := words hdr | none
  guard (args == toString arity &&
    (metadata.isEmpty || (metadata.length == 2 && metadata.head? == some "file" &&
      (metadata[1]?.bind String.toNat?).isSome)))
  let (decls, ops) := rest.span (fun row => (Bundle.localType row).isSome)
  return ⟨← decimal ret.toList, ← decls.mapM Bundle.localType, ← bindRows [] (← ops.mapM Bundle.opWords) rows⟩

private def Body.call (b : Body) (name : String) : Option Nat := do
  decimal (← b.roles.lookup name).toList

private abbrev TypeRoles := List (String × Nat)

private def typeRoles (b : Body) : Option TypeRoles := do
  [(0,"V"),(10,"C"),(48,"P"),(24,"R"),(32,"A"),(40,"B")].mapM fun (slot, role) => do
    return (role, ← b.locals[slot]?)

private def matchTypes (types : TypeRoles) (values : List Nat) (expected : String) : Bool :=
  let schema := (words expected).mapM (fun role => role.toNat? <|> types.lookup role)
  schema == some values

private structure TypeTable where
  prelude : List String
  rows : List (String × Nat)

private def TypeTable.get (table : TypeTable) (ty : Nat) : Option (List String) := do
  let (row, _) ← table.rows[ty]?
  let "type " :: _ :: tail := splitChar '"' row | none
  return (words (String.intercalate "\"" tail)).drop 1

private def checkRef (table : TypeTable) (ty : Nat) (kind : List String) : Option Unit := do
  let some ["ref", "shared", pointee] := table.get ty | none
  guard (table.get (← decimal pointee.toList) == some kind)

private def compoundTypes (t : TypeTable) (view pair comma result : Nat) : Bool := Id.run do
  let some (_, pos) := t.rows[result]? | return false
  return t.get comma == some ["struct","copy","\"0\"",toString view,"\"1\"","4","\"2\"","1"] &&
    t.get pair == some ["struct","copy","\"0\"","1","\"1\"","1"] && t.get result == some ["enum","copy"] &&
    (t.prelude.drop (pos+1)).take 3 == [s!"variant \"Ok\" \"0\" {pair}", "variant \"Err\" \"0\" 9", "endtype"]

private def layouts (table : TypeTable) (r : TypeRoles) : Option Unit := do
  let [view,comma,pair,result,short,long] := r.map Prod.snd | none
  checkRef table view ["slice","shared","5"]
  checkRef table short ["array","5","5"]
  checkRef table long ["array","5","10"]
  guard (compoundTypes table view pair comma result)

private def cleanTypes (table : TypeTable) (roles : TypeRoles) : Option Unit := do
  let primitives := [(0,["unit"]),(1,["bool"]),(4,["int","64","unsigned"]),
    (5,["int","8","unsigned"]),(9,["int","16","unsigned"])]
  for (ty,decl) in primitives do guard (table.get ty == some decl)
  let live := primitives.map Prod.fst ++ roles.map Prod.snd
  for row in table.prelude do
    if row.startsWith "destructor " then
      let ["destructor", ty, _] := words row | none
      guard (!live.contains (← decimal ty.toList))

structure Sites where
  options : Nat
  tokens : Nat
  same : Nat
  lower : Nat
  deriving Repr

private def helpers (file : List String) (o : Body) (roles : TypeRoles) (expectedToken same : Nat) :
    Option (Nat × Nat) := do
  let tokens ← o.call "$tokens"
  let t ← body file tokens 1 allTokens
  guard (matchTypes roles t.locals tokenTypes && t.result == 1 && (← t.call "$classifier") == expectedToken)
  let s ← body file same 2 sameBytes
  guard (matchTypes roles s.locals sameTypes && s.result == 1)
  let lower ← s.call "$lower"
  let l ← body file lower 1 lowerByte
  guard (matchTypes roles l.locals lowerTypes && l.result == 5)
  return (tokens,lower)

/-- Check every instruction of the four selected bodies. The tuple read at
    PC 12 supplies the next cursor at 93..94. The boolean read at 14
    chooses the final return or this update. Both literal token comparisons
    use the saved trimmed range; the accumulated flags short-circuit. -/
def audit (file : List String) (options comma trim classifier same : Nat) : Option Sites := do
  let o ← body file options 1 optionLoop
  let roles ← typeRoles o
  guard (some o.result == roles.lookup "R" && matchTypes roles o.locals optionTypes)
  guard ((← o.call "$comma") == comma && (← o.call "$trim") == trim && (← o.call "$same") == same)
  let prelude := file.takeWhile (!·.startsWith "fn ")
  let table := TypeTable.mk prelude (prelude.zipIdx.filter (·.1.startsWith "type "))
  layouts table roles
  cleanTypes table roles
  let (tokens,lower) ← helpers file o roles classifier same
  return ⟨options,tokens,same,lower⟩

end Vva.HttpRejection.Connection
