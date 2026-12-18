import HttpDropLayouts
import HttpOwnerCertificate

namespace Vva.HttpRejection.PrefixOwners
open Vva.Input

/-- `true` denotes an enum shell whose only active payload has moved. -/
abbrev Frame := List (String × Bool)

private def intact (s : Frame) (slot : String) : Bool := s.lookup slot == some false
private def erase (s : Frame) (slot : String) := s.eraseP (·.1 == slot)

private def fresh (s : Frame) (dst : String) : Option Frame := do
  guard ((s.lookup dst).isNone)
  return (dst,false) :: s

private def takeSlot (s : Frame) (slot : String) : Option Frame := do
  guard (intact s slot)
  return erase s slot

private structure Layout where
  locals : Array Nat
  drops : List Nat
  singleOk : List Nat
  /-- A scalar with trivial overwrite in this file. -/
  scalars : List Nat

private def typeAt (l : Layout) (slot : String) : Option Nat := do
  l.locals[← decimal slot.toList]?

private def destroy (l : Layout) (s : Frame) (slot : String) : Option Frame := do
  guard ((s.lookup slot).isSome && l.drops.contains (← typeAt l slot))
  return erase s slot

private def assign (l : Layout) (s : Frame) (src dst : String) : Option Frame := do
  let rest ← takeSlot s src
  guard (src != dst)
  if (rest.lookup dst).isSome then
    guard (intact rest dst && l.scalars.contains (← typeAt l dst))
    fresh (erase rest dst) dst
  else fresh rest dst

private def observe (s : Frame) (dst base : String) : Option Frame := do
  guard (intact s base)
  fresh s dst

private def build (s : Frame) (dst : String) (args : List String) : Option Frame := do
  fresh (← args.foldlM takeSlot s) dst

private def movePayload (l : Layout) (s : Frame) (dst base : String) : Option Frame := do
  guard (l.singleOk.contains (← typeAt l base))
  let rest ← takeSlot s base
  fresh ((base,true) :: rest) dst

/-- Transfer only the operand shapes reached in the admitted parser.
    Numeric tags, ordinals and field indices occupy separate spaces.
    Whole-file admission supplies the types, tag facts and loan validity.
    A normal call consumes its arguments and initializes its destination. -/
private def step (l : Layout) (s : Frame) (row : List String) : Option Frame := do
  match row with
  | ["unit",dst] | ["int",dst,_] | ["text",dst,_] => fresh s dst
  | ["read",dst,"copy",src] | ["read",dst,"copy",src,"field",_]
  | ["read",dst,"copy",src,"variant",_,"0"] | ["tag-test-place",dst,_,src]
  | ["borrow",dst,"shared",src] | ["borrow",dst,"shared",src,"deref"]
  | ["slice-borrow",dst,"shared",src,"deref"] => observe s dst src
  | ["read",dst,"copy",src,"deref","index",idx] =>
    guard (intact s idx)
    observe s dst src
  | ["read",dst,"move",src,"variant","0","0"] => movePayload l s dst src
  | ["view-range",dst,"shared","exclusive",lo,hi,src,"deref"] =>
    guard (intact s src)
    build s dst [lo,hi]
  | ["assign",src,dst] => assign l s src dst
  | ["drop",src] => destroy l s src
  | ["drop-if",src] => if (s.lookup src).isSome then destroy l s src else some s
  | ["unary",dst,_,src] | ["intrinsic",dst,"\"vec_len\"",src] => build s dst [src]
  | ["binary",dst,_,a,b] => build s dst [a,b]
  | "call" :: dst :: _ :: args | "variant" :: dst :: _ :: args => build s dst args
  | ["if",src] => takeSlot s src
  | ["return",src] =>
    let rest ← takeSlot s src
    guard rest.isEmpty
    return rest
  | ["else"] | ["end"] | ["loop"] | ["break"] | ["continue"] | "trap" :: _ => return s
  | _ => none

private def layout (file : List String) (locals : List Nat) : Option Layout := do
  let prelude := file.takeWhile (!·.startsWith "fn ")
  let destructors ← (prelude.filter (·.startsWith "destructor ")).mapM fun line => do
    let ["destructor",ty,target] := words line | none
    let _ ← decimal target.toList
    decimal ty.toList
  let types := prelude.filter (·.startsWith "type ")
  guard ((types[1]?.bind Bundle.typeWords) == some ["bool"] &&
    (types[4]?.bind Bundle.typeWords) == some ["int","64","unsigned"])
  let drops := locals.eraseDups.filter (simpleDrop prelude destructors types.length)
  guard (drops.contains 1 && drops.contains 4)
  let indexed := prelude.zipIdx.filter (·.1.startsWith "type ")
  let singleOk := locals.eraseDups.filter fun t => Id.run do
    let some (hdr,pos) := indexed[t]? | return false
    let some ["enum","move"] := Bundle.typeWords hdr | return false
    let some line := prelude[pos+1]? | return false
    let ["variant","\"Ok\"","\"0\"",child] := words line | return false
    return child.toNat?.isSome
  return ⟨locals.toArray,drops,singleOk,[1,4]⟩

private def ordered (s : Frame) := s.mergeSort (fun a b => a.1 ≤ b.1)

private def flow (l : Layout) (rows : Array (List String)) (ops : Array StructuredControl.Op)
    (edges : List (Nat × Nat)) (pc : Nat) (s : Frame) : Option (Frame × List Nat) := do
  let row ← rows[pc]?
  let op ← ops[pc]?
  let out ← step l s row
  return (ordered out, ControlMap.interpreterTargets op pc (edges.lookup pc))

structure Summary where
  visited : Nat := 0
  drops : Nat := 0
  conditionalDrops : Nat := 0
  partialDrops : List Nat := []
  returns : List Nat := []
  traps : List Nat := []
  backedges : List (Nat × Nat) := []
  deriving Repr

private def count (summary : Summary) (row : List String) (pc : Nat) (s : Frame) : Summary := Id.run do
  let t := {summary with visited := summary.visited+1}
  match row with
  | ["drop",_] => return {t with drops := t.drops+1}
  | ["drop-if",slot] =>
    let partials := if s.lookup slot == some true then pc :: t.partialDrops else t.partialDrops
    return {t with conditionalDrops := t.conditionalDrops+1, partialDrops := partials}
  | ["return",_] => return {t with returns := pc :: t.returns}
  | "trap" :: _ => return {t with traps := pc :: t.traps}
  | _ => return t

private def joinAt (seen : Array (Option Frame)) (dst : Nat) (out : Frame) : Option (Array (Option Frame)) := do
  let entry ← seen[dst]?
  match entry with
  | none => return seen.set! dst (some out)
  | some stored =>
    guard (stored == out)
    return seen

private def scan (l : Layout) (rows : Array (List String)) (ops : Array StructuredControl.Op)
    (edges : List (Nat × Nat)) : Except String (Array (Option Frame) × Summary) := do
  let mut seen : Array (Option Frame) := Array.replicate 1283 none
  seen := seen.set! 0 (some [("0",false),("1",false)])
  let mut result : Summary := {}
  for pc in [:1282] do
    let some frame := seen[pc]! | continue
    let some row := rows[pc]? | throw s!"missing instruction {pc}"
    let some op := ops[pc]? | throw s!"missing edge {pc}"
    let some out := step l frame row | throw s!"owner transfer {pc} {reprStr row}"
    result := count result row pc frame
    for dst in ControlMap.interpreterTargets op pc (edges.lookup pc) do
      if dst ≤ pc then
        unless (seen[dst]?.join).isSome do throw s!"unvisited backedge {pc}"
        result := {result with backedges := (pc,dst) :: result.backedges}
      let some merged := joinAt seen dst (ordered out) | throw s!"owner states differ at {pc} → {dst}"
      seen := merged
  return (seen,result)

def audit (file block : List String) (controls : Bool) : Except String Summary := do
  let some ("fn" :: _ :: "2" :: _ :: _) := block.head?.map words | throw "parser parameters"
  let (decls, code) := (block.drop 1).span (fun row => (Bundle.localType row).isSome)
  let some locals := decls.mapM Bundle.localType | throw "locals"
  let some rows := code.mapM Bundle.opWords | throw "instructions"
  let some ops := rows.mapM controlOp | throw "edges"
  let some jumps := StructuredControl.edges ops | throw "structured control"
  let some l := layout file locals | throw "cleanup layouts"
  let (seen,summary) ← scan l rows.toArray ops.toArray jumps
  let verify := fun table => OwnerCertificate.checked table 1282 [("0",false),("1",false)]
    (flow l rows.toArray ops.toArray jumps)
  unless verify seen do throw "owner certificate failed"
  let some field := seen[675]?.join | throw "field entry missing"
  let some resume := seen[1267]?.join | throw "field acceptance missing"
  let some expected := ((rows.drop 640).take 28).mapM (fun row =>
    match row with | ["drop",slot] => some (slot,false) | _ => none) | throw "field error cleanup"
  unless field == ordered expected && resume == field && (seen[1282]?.join).isSome do
    throw "field owner inventory changed"
  for ret in [668,722,775,823,901,950,1002,1051,1103,1152,1212] do
    let some ["return",resultSlot] := rows[ret]? | throw s!"expected field return at {ret}"
    let some before := seen[ret-28]?.join | throw s!"missing field cleanup at {ret-28}"
    let some drops := ((rows.drop (ret-28)).take 28).mapM (fun row =>
      match row with | ["drop",slot] => some (slot,false) | _ => none) | throw s!"field cleanup rows at {ret}"
    unless drops == expected && before == ordered ((resultSlot,false) :: expected) do
      throw s!"field cleanup inventory at {ret-28}"
  unless summary.partialDrops.reverse == [915,1016,1117] do throw "moved text payload cleanup"
  if controls then
    for pc in [675,915,1267,409] do
      if verify (seen.set! pc none) then throw s!"missing owner state accepted at {pc}"
    let some shell := seen[915]?.join | throw "missing text shell"
    let intactShell := shell.map fun (slot,_) => (slot,false)
    if verify (seen.set! 915 (some intactShell)) then throw "invented intact string accepted"
  return summary

end Vva.HttpRejection.PrefixOwners
