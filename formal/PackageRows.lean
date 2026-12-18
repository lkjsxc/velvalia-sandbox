import PackageRule
import Input

/-! Strict complete-file decoder for the executed package controls. It supports
scalar/record/reference declarations and straight-line rows in these fixtures.
No unrecognized declaration, metadata or body row is silently skipped. This is
not a refinement proof for the production parser, schema or checker. -/
namespace PackageRows
open PackageRule

private def words (s : String) : List String := (Vva.Input.splitChar ' ' s).filter (· != "")
private def n (s : String) : Option Nat := Vva.Input.decimal s.toList
private def named (tag row : String) : Option (String × List String) := do
  let head :: name :: tail := Vva.Input.splitChar '"' row | none
  guard (head == tag ++ " " && !name.isEmpty && !tail.isEmpty)
  return (name,words (String.intercalate "\"" tail))

inductive Shape
  | scalar (key : List String) | record (fields : List Nat) | reference (to : Nat)
  deriving DecidableEq, Repr

/-- Restricted declaration summary: record field names are parsed but erased.
The grammar excludes must-consume syntax instead of modelling that flag. -/
structure Decl where
  name : String
  shape : Shape
  copy : Bool
  sealed : Bool := false
  deriving DecidableEq, Repr

private def fields : List String → Option (List Nat)
  | [] => some []
  | name :: ty :: rest => do
    guard (name.toList.head? == some '"' && name.toList.getLast? == some '"')
    return (← n ty) :: (← fields rest)
  | _ => none

private def declaration (row : String) : Option Decl := do
  let (name,ts) ← named "type" row
  match ts with
  | "struct" :: "sealed" :: mode :: fs => do
    guard (mode == "move" || mode == "copy")
    return ⟨name,.record (← fields fs),mode == "copy",true⟩
  | "struct" :: mode :: fs => do
    guard (mode == "move" || mode == "copy")
    return ⟨name,.record (← fields fs),mode == "copy",false⟩
  | ["ref",mode,target] => do
    guard (mode == "shared" || mode == "mut")
    return ⟨name,.reference (← n target),mode == "shared",false⟩
  | ["int",bits,sign] => do
    let width ← n bits
    guard ([8,16,32,64,128].contains width && (sign == "signed" || sign == "unsigned"))
    return ⟨name,.scalar ts,true,false⟩
  | [scalar] => do
    guard (["unit","bool","f32","f64","char"].contains scalar)
    return ⟨name,.scalar ts,true,false⟩
  | _ => none

structure Function where
  name : String
  parameters : Nat
  result : Nat
  locals : List Nat
  localMeta : List String
  rows : List String
  deriving DecidableEq, Repr

private def function (lines : List String) : Option Function := do
  let head :: rest := lines | none
  let (name,[params,result]) ← named "fn" head | none
  let (localRows,code) := rest.span (fun s => (words s).head? == some "local")
  let locals ← localRows.mapM fun s => do
    let (name,[ty,mode]) ← named "local" s | none
    guard (mode == "let" || mode == "mut")
    return ((← n ty),name ++ " " ++ mode)
  let count ← n params
  guard (count ≤ locals.length)
  return ⟨name,count,← n result,locals.map Prod.fst,locals.map Prod.snd,code⟩

structure Program where
  types : List Decl
  destructors : List (Nat × Nat)
  functions : List Function
  sealMember : Option (Nat × Nat)
  deriving DecidableEq, Repr

private def functions (lines : List String) : Option (List Function) := do
  let mut active : List String := []
  let mut out : List Function := []
  for row in lines do
    if row == "endfn" then
      guard (!active.isEmpty)
      out := out ++ [← function active]
      active := []
    else if (words row).head? == some "fn" then
      guard active.isEmpty
      active := [row]
    else
      guard (!active.isEmpty)
      active := active ++ [row]
  guard active.isEmpty
  return out

private def rawRow (count : Nat) (f : Function) (line : String) : Option Unit := do
  let site :: tokens := words line | none
  guard (site.toList.head? == some '@')
  let slot := fun s => do let i ← n s; guard (i < f.locals.length); pure i
  let slots := fun ss => ss.mapM slot
  match tokens with
  | ["read",d,mode,s] => do
    let _ ← slots [d,s]; guard (mode == "move" || mode == "copy")
  | ["read",d,mode,s,"field",field] => do
    let _ ← slots [d,s]; let _ ← n field; guard (mode == "move" || mode == "copy")
  | "struct" :: d :: args => do let _ ← slots (d :: args); pure ()
  | ["return",s] | ["drop",s] | ["drop-if",s] | ["unit",s] => do let _ ← slot s; pure ()
  | ["assign",s,d] => do let _ ← slots [s,d]; pure ()
  | ["int",d,value] => do let _ ← slot d; let cs := value.toList; let _ ← Vva.Input.decimal (if cs.head? == some '-' then cs.drop 1 else cs); pure ()
  | ["binary",d,op,a,b] => do
    let _ ← slots [d,a,b]; guard (["+","-","*","/","%","==","!=","<",">","<=",">="].contains op)
  | "call" :: d :: target :: args => do
    let _ ← slots (d :: args); guard ((← n target) < count)
  | "trap" :: message => do
    guard (!message.isEmpty && message.head!.toList.head? == some '"' &&
      message.getLast!.toList.getLast? == some '"')
  | _ => none

/-- Every function's rows are consumed, including nonselected client/Drop bodies. -/
def program (rows : List String) : Option Program := do
  let "velvalia-ir 1" :: rest := rows | none
  let (sources,rest) := rest.span (fun s => (words s).head? == some "source")
  for s in sources do
    let ["source ",name,""] := Vva.Input.splitChar '"' s | none
    guard (!name.isEmpty)
  let (types,rest) := rest.span (fun s => (words s).head? == some "type")
  let ts ← types.mapM declaration
  guard (!ts.isEmpty && (ts.map Decl.name).eraseDups.length == ts.length)
  for d in ts do
    let children := match d.shape with
      | .scalar _ => [] | .record fs => fs | .reference to => [to]
    guard (children.all (· < ts.length))
  let (dropRows,body) := rest.span (fun s => (words s).head? == some "destructor")
  let drops ← dropRows.mapM fun r => do
    let ["destructor",ty,fn] := words r | none
    return (← n ty,← n fn)
  -- The transfer fixtures declare at most one member after the last function.
  let (body,members) := body.span (fun s => (words s).head? != some "seal-members")
  let fs ← functions body
  let member ← match members with
    | [] => pure none
    | [row] => do
      let ["seal-members",ty,fn] := words row | none
      let i ← n ty
      let j ← n fn
      guard ((← ts[i]?).sealed && !(← fs[j]?).rows.isEmpty)
      pure (some (i,j))
    | _ => none
  guard (!fs.isEmpty && drops.all (fun (ty,fn) => ty < ts.length && fn < fs.length))
  guard ((drops.map Prod.fst).eraseDups.length == drops.length)
  for f in fs do
    guard (f.result < ts.length && f.locals.all (· < ts.length))
    let _ ← f.rows.mapM (rawRow fs.length f)
  return ⟨ts,drops,fs,member⟩

/-- The fixture clients import the family and cannot declare local members. -/
private def clientProgram (rows : List String) : Option Program := do
  let p ← program rows
  guard p.sealMember.isNone
  return p

private def ownedGraph (p : Program) (principal : String) : Nat → Nat → Option (Bool × List String)
  | 0,_ => none
  | fuel+1,ty => do
    let d ← p.types[ty]?
    let children ← match d.shape with
      | .scalar _ => pure []
      | .record fs => fs.mapM (ownedGraph p principal fuel)
      | .reference _ => none
    let ownDrop ← match p.destructors.lookup ty with
      | none => pure []
      | some id => do
        let f ← p.functions[id]?
        let [localTy] := f.locals | none
        let reference ← p.types[localTy]?
        guard (f.parameters == 1 && f.result == 0 && reference.shape == .reference ty && !reference.copy)
        pure [principal ++ "/" ++ toString ty ++ "/" ++ toString id ++ "/" ++ f.name]
    let drops := (ownDrop ++ children.flatMap Prod.snd).eraseDups
    guard (!d.copy || (drops.isEmpty && children.all Prod.fst))
    return (d.copy,drops)

/-- Successful ownedGraph paths exclude references; the declaration grammar
excludes must-consume. Thus views/mustConsume are constant false in this slice,
not independently derived production predicates. Effects are not modelled. -/
def actual (p : Program) (principal : String) (ty : Nat) : Option Actual := do
  let (copy,targets) ← ownedGraph p principal (p.types.length + 1) ty
  return ⟨copy,if targets.isEmpty then none else some (String.intercalate ";" targets),false,false,[]⟩

private def roleOf (brand : Brand) (arg rep ty : Nat) : Role :=
  if ty = rep then .family brand else if ty = arg then .parameter else .scalar

private def mode (s : String) : Option Mode :=
  if s == "move" then some .move else if s == "copy" then some .copy else none

private def decodeOp (p : Program) (f : Function) (brand : Brand)
    (arg rep : Nat) (strict : Bool) (roles : List Role) (tokens : List String) : Option Op := do
  let ty := fun s => do f.locals[← n s]?
  let kind := fun s => do roles[← n s]?
  let scalar := fun ss => do
    if strict then guard ((← ss.mapM kind).all (· == .scalar))
    pure (Op.scalar tokens)
  match tokens with
  | "struct" :: d :: args => do
    if (← ty d) == rep then
      let [s] := args | none
      guard ((← ty s) == arg)
      return .make brand (← n d) (← n s)
    else
      guard (!strict)
      let .record fields := (← p.types[← ty d]?).shape | none
      guard (fields == (← args.mapM ty))
      return .scalar tokens
  | ["read",d,m,s] => do
    guard ((← ty d) == (← ty s))
    return .transfer (← kind s) (← mode m) (← n d) (← n s)
  | ["read",d,m,s,"field",field] => do
    let k ← n field
    let source ← ty s
    let .record fields := (← p.types[source]?).shape | none
    guard (fields[k]? == some (← ty d))
    if source == rep then
      guard (k == 0 && (← ty d) == arg)
      return .take brand (← mode m) (← n d) (← n s)
    else
      guard (!strict)
      return .scalar tokens
  | ["drop",s] => return .drop (← kind s) false (← n s)
  | ["drop-if",s] => return .drop (← kind s) true (← n s)
  | ["assign",s,d] => do
    guard ((← ty d) == (← ty s))
    return .transfer (← kind s) .move (← n d) (← n s)
  | ["return",s] => do
    guard ((← ty s) == f.result)
    return .ret (← kind s) (← n s)
  | ["int",d,_] | ["unit",d] => scalar [d]
  | ["binary",d,_,a,b] => scalar [d,a,b]
  | "call" :: _ | "trap" :: _ => do guard (!strict); pure (.scalar tokens)
  | _ => none

private def bodyWithRoles (p : Program) (id arg rep : Nat) (brand : Brand) (strict : Bool) (roles : List Role) : Option Body := do
  let f ← p.functions[id]?
  guard (roles.length == f.locals.length)
  let rows ← f.rows.mapM fun line => do
    let site :: ts := words line | none
    return (⟨site,← decodeOp p f brand arg rep strict roles ts⟩ : Row)
  return ⟨f.result,f.parameters,f.locals,f.localMeta,rows⟩

def body (p : Program) (id arg rep : Nat) (brand : Brand) (strict : Bool) : Option Body := do
  let f ← p.functions[id]?
  bodyWithRoles p id arg rep brand strict (f.locals.map (roleOf brand arg rep))

structure Descriptor where
  file : String
  brand : Brand
  operation : String
  argument : Nat
  representation : Nat
  function : Nat
  mapping : Option (List Nat)
  deriving DecidableEq, Repr

def descriptor (row : String) : Option Descriptor := do
  let file :: owner :: family :: operation :: arg :: rep :: fn :: rest := words row | none
  let mapping ← match rest with
    | [] => pure none
    | [map] => ((Vva.Input.splitChar ',' map).mapM n).map some
    | _ => none
  guard (!owner.isEmpty && !family.isEmpty && !operation.isEmpty)
  return ⟨file,⟨owner,family⟩,operation,← n arg,← n rep,← n fn,mapping⟩

private def representation (p : Program) (arg rep : Nat) : Bool :=
  arg != rep && (p.types[rep]?).any (fun d =>
    d.sealed && !d.copy && d.shape == .record [arg]) && !(p.destructors.lookup rep).isSome

private def initial (t : Template) : Option Form := do
  guard (t.body.parameters == 1)
  let first ← t.body.locals[0]?
  if first == t.parameter then
    guard (t.body.result == t.representation)
    pure .payload
  else
    guard (first == t.representation && t.body.result == t.parameter)
    pure .wrapped

def flow (t : Template) : Option State := do
  run (entry (← initial t)) (← actions t.body.rows)

/-- Normal-return make/take-shaped token transfer only. Production templates
that destroy T, trap or branch are outside this decoded admission predicate. -/
def template (rows : List String) (d : Descriptor) : Option Template := do
  guard d.mapping.isNone
  let p ← program rows
  guard (p.sealMember == some (d.representation,d.function))
  let param ← p.types[d.argument]?
  guard (param.shape == .record [] && !param.copy && !param.sealed &&
    !(p.destructors.lookup d.argument).isSome && representation p d.argument d.representation)
  let f ← body p d.function d.argument d.representation d.brand true
  let t : Template := ⟨d.brand,d.operation,d.argument,d.representation,f⟩
  guard (abstractRows t)
  let finished ← flow t
  guard finished.returned
  return t

private def mapShape (types : List Nat) : Shape → Option Shape
  | .scalar key => pure (.scalar key)
  | .record fs => return .record (← fs.mapM (fun i => types[i]?))
  | .reference to => return .reference (← types[to]?)

/-- Pinned to src/ir.vva::primitives(): (), bool, i32, i64, usize, u8, f64.
This constant and the quoted fixture headers must change with that table; their
agreement is an explicit source-to-model obligation, not a proved extraction. -/
private def canonicalPrimitiveCount : Nat := 7

/-- This summary checks shapes/Copy/seal and canonical primitive indices. It
omits record field names and cannot represent must-consume declarations;
production compares full substituted Type values, a stronger obligation. -/
private def schema (owner client : Program) (t : Template) (d : Descriptor) (map : List Nat) : Bool := Id.run do
  if map.length != owner.types.length || !representation client d.argument d.representation then return false
  for (decl,i) in owner.types.zipIdx do
    let some to := map[i]? | return false
    if i < canonicalPrimitiveCount then
      if to != i then return false
    let some actual := client.types[to]? | return false
    if i != t.parameter && i != t.representation then
      if mapShape map decl.shape != some actual.shape || decl.copy != actual.copy || decl.sealed != actual.sealed then return false
  return true

def candidate (ownerRows clientRows : List String) (td id : Descriptor)
    (consumer : String) : Option (Template × Actual × Instance) := do
  let t ← template ownerRows td
  let p ← program ownerRows
  let q ← clientProgram clientRows
  let map ← id.mapping
  guard (schema p q t id map)
  let facts ← actual q consumer id.argument
  let f ← bodyWithRoles q id.function id.argument id.representation id.brand true
    (t.body.locals.map (roleOf id.brand t.parameter t.representation))
  return (t,facts,⟨id.brand,id.operation,id.argument,id.representation,map,f⟩)

def admitted (ownerRows clientRows : List String) (td id : Descriptor) (consumer : String) : Bool :=
  ((candidate ownerRows clientRows td id consumer).map (fun (t,a,i) => corresponds t a i)).getD false

/-- Ordinary client rows receive only their explicitly permitted full brands,
regardless of names or the existence of a certified operation next to them. -/
def client (rows : List String) (d : Descriptor) (function : Nat) : Option Body := do
  body (← clientProgram rows) function d.argument d.representation d.brand false

def clientAdmitted (rows : List String) (d : Descriptor) (function : Nat) (permitted : List Brand) : Bool :=
  ((client rows d function).map (fun f => clientBodyOK permitted f.rows)).getD false

end PackageRows
