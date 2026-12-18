import OpaqueAdmission
import Input

/-! Closed, kernel-reducible decoder for the two-unit fixtures. Every row of both
files is consumed. The control harness imports the provider's types and functions
into identically numbered candidate slots via their checked interface bindings.
This fragment checks the entire matching type rows and parameter signatures.
Cryptography, base IR typing and the production interface projection are external. -/
namespace UnitSealRows
open UnitSeal Vva.Input

private def n (s : String) : Option Nat := decimal s.toList

private def kind (s : String) : Option String := (words s).head?

private def named (tag row : String) : Option (String × List String) := do
  let h :: name :: after := splitChar '"' row | none
  guard (h == tag ++ " " && !name.isEmpty && !after.isEmpty)
  return (name, (words (String.intercalate "\"" after)).filter (· != ""))

private def fields : List String → Option (List Nat)
  | [] => some []
  | label :: ty :: rest => do
    guard (label.toList.head? == some '"' && label.toList.getLast? == some '"')
    return (← n ty) :: (← fields rest)
  | _ => none

private def typeDecl (chunk : List String) : Option Decl := do
  let line :: body := chunk | none
  let (_,ts) ← named "type" line
  let flags := fun (mode : String) => mode == "copy" || mode == "move"
  let data := fun (mode : String) (sealed_ : Bool) (fs : List String) => do
    guard (flags mode || mode == "consume")
    guard body.isEmpty
    return (⟨.record (← fields fs),if sealed_ || mode == "consume" then .local [] else .openType⟩ : Decl)
  let sum := fun (mode : String) (sealed_ : Bool) => do
    guard (flags mode)
    let "endtype" :: rev := body.reverse | none
    let variants ← rev.reverse.mapM fun v => do let (_,fs) ← named "variant" v; fields fs
    return (⟨.sum variants,if sealed_ then .local [] else .openType⟩ : Decl)
  match ts with
  | "struct" :: "sealed" :: flag :: fs => data flag true fs
  | "struct" :: flag :: fs => data flag false fs
  | ["enum","sealed",flag] => sum flag true
  | ["enum",flag] => sum flag false
  | ["dyn"] => do
    let "endtype" :: rev := body.reverse | none
    let sigs ← rev.reverse.mapM fun row => do
      let (_, mode :: result :: args) ← named "slot" row | none
      guard (mode == "shared" || mode == "mut")
      return (← args.mapM n) ++ [← n result]
    return ⟨.edges sigs.flatten,.openType⟩
  | _ =>
    guard body.isEmpty
    let shape ← match ts with
      | ["int",bits,sign] => do
        let _ ← n bits; guard (sign == "signed" || sign == "unsigned"); pure Shape.leaf
      | [scalar] => do guard (["unit","bool","f64","f32","char","str"].contains scalar); pure .leaf
      | ["ref",mode,t] => do guard (mode == "shared" || mode == "mut"); pure (Shape.ref (← n t))
      | "function" :: ret :: args => do pure (Shape.edges ((← args.mapM n) ++ [← n ret]))
      | ["box",t] => do pure (Shape.box (← n t))
      | ["vec",t] | ["slice",_,t] | ["array",t,_] => do pure (Shape.sequence (← n t))
      | ["cell",t] | ["refcell",t] => do pure (Shape.edges [← n t])
      | _ => none
    return ⟨shape,.openType⟩

private def typeChunks (rs : List String) : Option (List (List String)) := do
  let mut acc : List (List String) := []
  for row in rs do
    if kind row == some "type" then acc := [row] :: acc
    else
      let h :: rest := acc | none
      acc := (row :: h) :: rest
  return acc.reverse.map List.reverse

private def fnChunks (body : List String) (done_ : List (List String)) : List String → Option (List (List String))
  | [] => if body.isEmpty then some done_.reverse else none
  | r :: rs =>
    if r == "endfn" then do
      guard (!body.isEmpty)
      fnChunks [] (body.reverse :: done_) rs
    else do
      guard ((kind r == some "fn") == body.isEmpty)
      fnChunks (r :: body) done_ rs

private def steps (ls : List Nat) : List String → Option (List Segment)
  | [] => some []
  | "deref" :: ps => return .deref :: (← steps ls ps)
  | "field" :: k :: ps => return .field (← n k) :: (← steps ls ps)
  | "variant" :: t :: k :: ps => return .variantField (← n t) (← n k) :: (← steps ls ps)
  | "index" :: slot :: ps => do
    guard (ls[← n slot]? == some 4)
    return .index :: (← steps ls ps)
  | _ => none

private def rowOp (ls : List Nat) (tokens : List String) : Option Op := do
  let ty := fun (slot : String) => do ls[← n slot]?
  let path := fun (s : String) (ps : List String) => do return (⟨← ty s,← steps ls ps⟩ : Place)
  let slots := fun (ss : List String) => ss.mapM ty
  let whole := fun ss => do let _ ← slots ss; pure Op.whole
  match tokens with
  | "struct" :: d :: args => let _ ← slots args; return .construct (← ty d)
  | "variant" :: d :: tag :: args => let _ ← n tag; let _ ← slots args; return .construct (← ty d)
  | "read" :: d :: mode :: s :: ps =>
    let _ ← ty d; guard (mode == "move" || mode == "copy")
    return .place (if mode == "move" then .destructure else .project) (← path s ps)
  | "borrow" :: d :: mode :: s :: ps | "slice-borrow" :: d :: mode :: s :: ps =>
    let _ ← ty d
    guard (mode == "shared" || mode == "mut")
    return .place .borrow (← path s ps)
  | "view-range" :: d :: m :: bound :: a :: b :: s :: ps => do
    let _ ← slots [d,a,b]; guard ((m == "shared" || m == "mut") && (bound == "inclusive" || bound == "exclusive"))
    return .place .borrow (← path s ps)
  | "assign" :: value :: s :: ps => do let _ ← ty value; return .place .project (← path s ps)
  | "drop" :: s :: ps | "drop-if" :: s :: ps => return .place .destructure (← path s ps)
  | ["tag",d,s] => do let _ ← ty d; return .tag (← path s [])
  | ["tag-test",d,s,tag] => do let _ ← ty d; let _ ← n tag; return .tag (← path s [])
  | "tag-test-place" :: d :: tag :: s :: ps => do let _ ← ty d; let _ ← n tag; return .tag (← path s ps)
  | ["image-ref",d,_,_] => return .inspect .initialize (← ty d)
  | "intrinsic" :: d :: name :: args => do
    let _ ← slots args
    let dest ← ty d
    let spelling ← match splitChar '"' name with
      | ["",spelling,""] => some spelling
      | ["disjoint_mut"] => some "disjoint_mut"
      | _ => none
    if ["replace","clone","array_repeat","box_new","vec_new","vec_len","vec_push",
      "cell_new","cell_into_inner","cell_get","cell_replace"].contains spelling then return .whole
    if ["vec_pop","disjoint_mut","refcell_try_borrow","refcell_try_borrow_mut"].contains spelling then
      return .outer .intrinsic dest
    return .inspect .intrinsic dest
  | ["int",d,_] | ["text",d,_] | ["float",d,_] | ["unit",d] | ["return",d] | ["if",d] => whole [d]
  | ["unary",d,_,a] => whole [d,a]
  | ["binary",d,_,a,b] => whole [d,a,b]
  | ["else"] | ["end"] | ["loop"] | ["break"] | ["continue"] => some .whole
  | "trap" :: _ :: _ => some .whole
  | "call" :: d :: f :: args => do let _ ← n f; whole (d :: args)
  | ["bind",d,f,env] | ["dyn-bind",d,f,env] => do let _ ← n f; whole [d,env]
  | "dyn-call" :: d :: recv :: slot :: args => do let _ ← n slot; whole (d :: recv :: args)
  | "array" :: d :: args | "invoke" :: d :: args => whole (d :: args)
  | _ => none

/-- Enumerate stored reference leaves for the control fragment. Ordinary type
checking excludes inline recursive layouts. Fuel exhaustion refuses decoding. -/
private def viewPaths (ts : List Decl) : Nat → Nat → Option (List (List Segment))
  | 0,_ => none
  | fuel+1,ty => do
    let shape := (← ts[ty]?).shape
    if shape matches .ref _ then return [[]]
    let children : List (Segment × Nat) := match shape with
      | .record fields => fields.zipIdx.reverse.map (fun (t,i) => (.field i,t))
      | .sum variants => variants.zipIdx.reverse.flatMap fun (fs,v) =>
          fs.zipIdx.reverse.map (fun (t,i) => (.variantField v i,t))
      | _ => []
    let paths ← children.mapM fun (segment,t) => do
      return (← viewPaths ts fuel t).map (segment :: ·)
    return paths.flatten

/-- Each explicit selector keeps the actual metadata spelling. Header
shorthand expands to the same input and output structural paths. Production
reports the function's default line (1) for both forms. -/
private def contractPaths (ts : List Decl) (params : List Nat) (result : Nat)
    (header : String) (origin : List String) (leaves : List String) :
    Option (List (String × Place)) := do
  if origin.isEmpty then
    let groups ← leaves.mapM fun line => do
      let ["return-leaf","0",mode,idx,"field",k] := words line | none
      guard (mode == "exact" || mode == "bound")
      let t ← params[← n idx]?
      return [(line,(⟨result,[]⟩ : Place)),(line,⟨t,[.field (← n k)]⟩)]
    return groups.flatten
  guard leaves.isEmpty
  let results ← viewPaths ts (ts.length+1) result
  let inputs : List Place ← match origin with
    | ["from","static"] => pure []
    | ["from",slot] => do
      let t ← params[← n slot]?
      pure ((← viewPaths ts (ts.length+1) t).map (fun ps => ⟨t,ps⟩))
    | _ => none
  return results.flatMap fun resultPath =>
    ((⟨result,resultPath⟩ : Place) :: inputs).map (fun p => (header,p))

/-- A bounded, unprojected parameter origin returning exactly the same imported
nominal relates whole values. Ordinary loan checking still validates its body. -/
private def wholeOrigin (ts : List Decl) (params : List Nat) (result : Nat) (origin : List String) : Bool :=
  match origin, ts[result]? with
  | ["from",i], some ⟨_,.imported _⟩ => ((n i).bind (fun j => params[j]?)) == some result
  | _, _ => false

private structure Func where
  signature : List String × List Nat
  body : CheckedBody

private def function (types : List Decl) (id : Nat) (chunk : List String) : Option Func := do
  let header :: rest := chunk | none
  let (_, argc :: ret :: origin) ← named "fn" header | none
  let result ← n ret
  let params ← n argc
  guard (result < types.length)
  let (leaves,rest) := rest.span (fun s => kind s == some "return-leaf")
  let (locals,code) := rest.span (fun s => kind s == some "local")
  let ls ← locals.mapM fun r => do
    let (_, [t,m]) ← named "local" r | none
    guard (m == "let" || m == "mut")
    let idx ← n t
    guard (idx < types.length)
    return idx
  guard (params ≤ ls.length)
  let ops ← code.zipIdx.mapM fun (r,i) => do
    let token :: ws := words r | none
    guard (location token || match token.toList with
      | '@' :: digits => (decimal digits).getD 0 > 0
      | _ => false)
    return (⟨⟨id,i,token⟩,← rowOp ls ws⟩ : Row)
  guard (!ops.isEmpty || ls.length == params)
  let sig := (header :: leaves,ls.take params)
  if ops.isEmpty then return ⟨sig,⟨id,[]⟩⟩
  let paths ← if leaves.isEmpty && wholeOrigin types sig.2 result origin then pure []
    else contractPaths types sig.2 result header origin leaves
  let selectors := paths.zipIdx.map fun ((text,p),i) =>
    (⟨⟨id,i,text⟩,.place .contract p⟩ : Row)
  return ⟨sig,⟨id,selectors ++ ops⟩⟩

private structure RawFile where
  declarations : List (List String)
  types : List Decl
  functions : List Func

private def file (lines : List String) (imported : Option (String × RawFile)) : Option RawFile := do
  let "velvalia-ir 1" :: rows := lines | none
  let (members, rows) := rows.partition (fun row => kind row == some "seal-members")
  let (decls,fns) := rows.span fun s => kind s != some "fn"
  let (typeRows, witnesses) := decls.span (fun r => kind r != some "witness")
  let chunks ← typeChunks typeRows
  guard (chunks.take 7 == [["type \"()\" unit"],["type \"bool\" bool"],["type \"i32\" int 32 signed"],
    ["type \"i64\" int 64 signed"],["type \"usize\" int 64 unsigned"],["type \"u8\" int 8 unsigned"],["type \"f64\" f64"]])
  let names ← chunks.mapM fun block => do return (← named "type" (← block.head?)).1
  guard (names.eraseDups.length == names.length)
  let raw ← chunks.mapM typeDecl
  let ts ← match imported with
    | none => pure raw
    | some (provider,a) => do
      guard (chunks.take a.types.length == a.declarations)
      pure (raw.zipIdx.map fun (d,i) =>
        match d.authority with
        | .local _ => if i < a.types.length then {d with authority := .imported ⟨provider,i⟩} else d
        | _ => d)
  let chunksOfFunctions ← fnChunks [] [] fns
  let mut ts := ts
  let mut declared : List Nat := []
  for row in members do
    let "seal-members" :: nominal :: slots := words row | none
    let id ← n nominal
    let some d := ts[id]? | none
    let .local _ := d.authority | none
    guard (!declared.contains id)
    let definitions ← slots.mapM n
    guard (definitions.all (· < chunksOfFunctions.length)
      && (definitions.zip (definitions.drop 1)).all (fun (a,b) => a < b))
    declared := id :: declared
    ts := ts.set id {d with authority := .local definitions}
  let fs ← chunksOfFunctions.zipIdx.mapM fun (rs,i) => function ts i rs
  for id in declared do
    let some ⟨_,.local definitions⟩ := ts[id]? | none
    guard (definitions.all fun i => (fs[i]?.map (fun f => !f.body.rows.isEmpty)).getD false)
  for w in witnesses do
    let "witness" :: "borrowed" :: interface :: payload :: "none" :: methods := words w | none
    let some interfaceDecl := ts[← n interface]? | none
    let .edges _ := interfaceDecl.shape | none
    guard ((← n payload) < ts.length && !methods.isEmpty && (← methods.mapM n).all (· < fs.length))
  return ⟨chunks,ts,fs⟩

/-- Controls retain the raw type prefix. Function imports can be a subset of
the provider's exports. Match every bodyless stub to its complete owner signature.
Local function IDs refer to the candidate's own table. -/
def pair (provider consumer : String) (ownerRows clientRows : List String) : Option (List UnitView) := do
  guard (!provider.isEmpty && !consumer.isEmpty && provider != consumer)
  let a ← file ownerRows none
  let b ← file clientRows (some (provider,a))
  guard (!a.functions.isEmpty && a.functions.all (fun f => !f.body.rows.isEmpty))
  let (stubs,definitions) := b.functions.span (·.body.rows.isEmpty)
  let imports := stubs.map (·.signature)
  let exports := a.functions.map (·.signature)
  guard (!imports.isEmpty && imports.eraseDups.length == imports.length && imports.all exports.contains)
  guard (!definitions.isEmpty && definitions.all (fun f => !f.body.rows.isEmpty))
  return [⟨⟨provider,a.types⟩,a.functions.map (·.body)⟩,⟨⟨consumer,b.types⟩,definitions.map (·.body)⟩]

/-- Framed controls keep type references distinct from every other operand. -/
structure KeyRow where
  tokens : List String
  types : List Nat
  deriving DecidableEq, Repr

abbrev Key := List (Seal × KeyRow) × List KeyRow

private def labels : List String → Option (List String)
  | [] => some []
  | label :: _ :: rest => return label :: (← labels rest)
  | _ => none

/-- For the decoded struct/ref fragment, retain the exact reference-holder
indices. Interior holes use the unit type and trailing non-holders disappear. -/
private def holders (ts : List Decl) (members : List Nat) : Option (List Nat) := do
  let sparse ← members.mapM fun t => do
    return if (← viewPaths ts (ts.length + 1) t).isEmpty then 0 else t
  return (sparse.reverse.dropWhile (· == 0)).reverse

private def typeKey (ts : List Decl) (d : Decl) (block : List String) : Option KeyRow := do
  let [raw] := block | none
  let (name,tokens) ← named "type" raw
  match tokens, d.shape, d.authority with
  | "struct" :: "sealed" :: mode :: _, .record fs, .imported _ =>
    return ⟨[name,"struct","sealed",mode],← holders ts fs⟩
  | "struct" :: mode :: args, .record fs, .openType =>
    return ⟨[name,"struct",mode] ++ (← labels args),fs⟩
  | ["ref",mode,_], .ref target, .openType => return ⟨[name,"ref",mode],[target]⟩
  | _, .leaf, .openType => return ⟨name :: tokens,[]⟩
  | _, _, _ => none

private def bodyKey (row : String) : Option KeyRow := do
  match kind row with
  | some "fn" =>
    let (name,argc :: ret :: origin) ← named "fn" row | none
    return ⟨["fn",name,argc] ++ origin,[← n ret]⟩
  | some "local" =>
    let (name,[ty,mode]) ← named "local" row | none
    return ⟨["local",name,mode],[← n ty]⟩
  | some "endfn" => return ⟨[row],[]⟩
  | _ =>
    -- These instruction operands contain local/function/field indices only.
    let _ :: op :: _ := words row | none
    guard (["call","struct","borrow","read","drop","return"].contains op)
    return ⟨[row],[]⟩

private def KeyRow.compact (slots : List Nat) (r : KeyRow) : Option KeyRow := do
  return {r with types := ← r.types.mapM slots.idxOf?}

/-- Decode and validate both files before deriving the witness's canonical
input. Start with primitive, signature and local roots. Follow public edges
and number survivors in original order. No fixture in this precise fragment
has destructors, witnesses, declared effects or type-bearing instruction operands.
A spelling outside the fragment fails. -/
def reuseInput (provider consumer : String) (ownerRows clientRows : List String) :
    Option (OpaqueAdmission.Input Key) := do
  let [_,client] ← pair provider consumer ownerRows clientRows | none
  let "velvalia-ir 1" :: rows := clientRows | none
  let (decls,rest) := rows.span (fun r => kind r != some "fn" && kind r != some "witness")
  let chunks ← typeChunks decls
  let ts := client.scope.types
  guard (ts.length == chunks.length)
  let keys ← (ts.zip chunks).mapM fun (d,raw) => typeKey ts d raw
  let body ← rest.mapM bodyKey
  let roots := List.range 7 ++ body.flatMap KeyRow.types
  let ids := List.range ts.length
  let used := ids.foldl (fun seen _ => (seen ++ seen.flatMap (fun i =>
    (keys[i]?.map KeyRow.types).getD [])).eraseDups) roots
  let slots := ids.filter used.contains
  let declarations ← slots.mapM fun id => do
    return ((← ts[id]?).authority,← (← keys[id]?).compact slots)
  return ⟨client.scope,client.definitions,(declarations,← body.mapM (KeyRow.compact slots))⟩

inductive Verdict
  | malformed
  | admitted
  | denied (site : Site) (access : Use) (owner : Nominal)
  deriving DecidableEq, Repr

private def imageVerdict (units : List UnitView) : Verdict := Id.run do
  for u in units do
    for f in u.definitions do
      for r in f.rows do
        let some uses := requirements u.scope r.op | return .malformed
        for access in uses do
          if !permitted u.scope f.definition access then
            let some owner := u.scope.owner access.ty | return .malformed
            return .denied r.atSite access owner
  return .admitted

def verdict (p c : String) (a b : List String) : Verdict :=
  ((pair p c a b).map imageVerdict).getD .malformed

def standaloneVerdict (principal : String) (rows : List String) : Verdict :=
  ((file rows none).map fun parsed => imageVerdict [⟨⟨principal,parsed.types⟩,
    parsed.functions.map (·.body)⟩]).getD .malformed

def checked (p c : String) (a b : List String) : Bool :=
  ((pair p c a b).map admitImage).getD false

theorem file_owner_only (ok : checked p c a b = true) (decoded : pair p c a b = some image)
    (unitIn : u ∈ image) (bodyIn : f ∈ u.definitions) (rowIn : r ∈ f.rows)
    (access : Accesses u.scope r.op use) (sealedAt : u.scope.owner use.ty = some decl) :
    u.scope.principal = decl.principal := by
  have admitted : admitImage image = true := by simpa [checked,decoded] using ok
  exact (member_only admitted unitIn bodyIn rowIn access sealedAt).1

#print axioms file_owner_only
end UnitSealRows
