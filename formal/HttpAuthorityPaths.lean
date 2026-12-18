import HttpAuthorityTotal
import HttpFramingPaths

namespace Vva.HttpRejection.Authority
open Framing Vva.Input

private structure Body where
  rows : Array (List String)
  edges : List (Nat × Nat)

private def readBody (file : List String) (target : Nat) : Option Body := do
  let hdr :: tail ← callerBlockAt file target | none
  let "fn" :: _ :: "1" :: "1" :: meta := words hdr | none
  guard (meta.isEmpty || (meta.head? == some "file" && meta.length == 2))
  let (decls, code) := tail.span (fun row => (Bundle.localType row).isSome)
  let types ← decls.mapM Bundle.localType
  let view ← types.head?
  let allowed := [0,1,4,5,view]
  guard (types.all allowed.contains)
  let rows ← code.mapM Bundle.opWords
  let sites (accept : List String → Bool) := (rows.zipIdx.filter (fun (row,_) => accept row)).map Prod.snd
  guard (sites (fun r => r[0]? == some "read" && r[4]? == some "deref" && r[5]? == some "index") ==
    [19,40,203,384,435])
  guard (sites (fun r => r[0]? == some "binary" && r[2]? == some "\"+\"") == [135,181,330,403,469])
  let ty := fun (a : String) => (decimal a.toList).bind (fun i => types[i]?)
  for row in rows do
    match row with
    | ["binary", d, "\"+\"", a, b] =>
      guard (ty d == some 4 && ty a == some 4 && ty b == some 4)
    | ["read", d, "copy", "0", "deref", "index", i] =>
      guard (ty d == some 5 && ty i == some 4)
    | ["int", d, n] =>
      let val ← decimal n.toList
      match ← ty d with
      | 1 => guard (val < 2)
      | 4 => guard (val < 2^64)
      | 5 => guard (val < 256)
      | _ => none
    | _ => pure ()
  return ⟨rows.toArray, ← StructuredControl.edges (← rows.mapM controlOp)⟩

private structure Region where
  form : HostForm
  head : Nat
  cursor : String
  loaded : Nat
  offsetCopy : String
  byteTemp : String
  byteBody : Nat
  carriedByte : String
  increment : Nat
  backedge : Nat
  afterLoop : Nat

private def bracket : Region := ⟨.bracket,29,"18",41,"25","26",42,"28",133,142,144⟩
private def plain : Region := ⟨.plain,192,"106",204,"113","114",204,"115",328,337,339⟩
private def port : Region := ⟨.port,424,"219",436,"235","236",436,"237",467,476,478⟩

private def view : Framing.Slots := [("0",.bytes)]
/-- During a port visit this independent word denotes the saved colon offset.
    It may only be carried or dropped; each cut compares the symbolic roots. -/
private def fixed (r : Region) : Framing.Slots :=
  if r.form == .port then ("11", .len .peer) :: view else view
private def live (r : Region) : Framing.Slots := (r.cursor,.index) :: fixed r
private def exact (x y : Framing.Slots) := x.length == y.length && x.all fun (k,v) => y.lookup k == some v

private abbrev Cut := Nat × Framing.Slots × Path
private def segment (b : Body) (pc : Nat) (s : Framing.Slots) (ends : List Cut)
    (head : Nat := 3) (args : Framing.Slots := []) (index : String := "") : Option Path :=
  let cut := fun i => (ends.lookup i).map fun (expected, p) => fun locals => do
    guard (exact expected locals)
    return p
  trace {head, cut} b.rows b.edges args index b.rows.size pc s

private def entry (b : Body) : Option Unit := do
  let ends : List Cut := [(29,[("18",.lit 1)] ++ view,enter 0 (.lit 1)),
               (192,[("106",.lit 0)] ++ view,enter 1 (.lit 0))]
  guard (segment b 0 view ends == some entryPath)

private def suffix (b : Body) : Option Unit := do
  let endSlots : Framing.Slots := [("11",.index),("219",succ .index)] ++ view
  let path ← segment b 366 (("11",.index) :: view) [(424,endSlots,.returned (.pair .index (succ .index)))]
  guard (path == suffixPath)

private def region (b : Body) (r : Region) (lower : Nat) : Option Path := do
  let saved := live r
  let afterRead := [(r.byteTemp,here),(r.offsetCopy,.index)] ++ saved
  let readEnds := [(r.loaded,afterRead,enter 0 here),(r.afterLoop,saved,enter 1 .index)]
  guard (segment b r.head saved readEnds == some headPath)
  -- The bracket call consumes the loaded byte, retaining its copied cursor.
  let classifySlots ← if r.form == .bracket then do
      let ["call", d, dest, src] ← b.rows[r.loaded]? | none
      guard (src == r.byteTemp && dest == toString lower && r.byteBody == r.loaded + 1)
      guard ((decimal d.toList).map toString == some d && (saved.lookup d).isNone && d != r.offsetCopy)
      pure ([(d,Value.parameter),(r.offsetCopy,.index)] ++ saved)
    else pure ([(r.byteTemp,Value.parameter),(r.offsetCopy,.index)] ++ saved)
  let incSlots := (r.carriedByte,Value.parameter) :: saved
  let paths ← segment b r.byteBody classifySlots [
    (r.increment,incSlots,enter 2 (.lit 0)),(r.afterLoop,saved,enter 1 (.lit 0))]
  guard (b.rows[r.backedge]? == some ["continue"] && b.edges.lookup r.backedge == some r.head)
  guard (segment b r.increment incSlots [] r.head (fixed r) r.cursor == some advancePath)
  let colon := if r.form == .bracket then succ .index else Value.index
  let out : List Cut := if r.form == .port then [] else [(366,("11",colon) :: view,enter 2 colon)]
  guard (segment b r.afterLoop saved out == some (exitPath r.form))
  return paths

structure VerifiedBody where
  sites : FieldCallees.Sites
  machine : Machine
  checked : machine.Checked

def audit (file : List String) (caller : Nat) : Option VerifiedBody := do
  let sites ← FieldCallees.audit file caller
  let leaf ← decodeByteFunction sites.lower 5 (← callerBlockAt file sites.lower)
  let b ← readBody file sites.authority
  entry b
  suffix b
  let br ← region b bracket sites.lower
  let host ← region b plain sites.lower
  let digits ← region b port sites.lower
  let m : Machine := ⟨leaf, fun f => match f with
    | .bracket => br | .plain => host | .port => digits⟩
  if h : FieldCallees.matchesLower leaf = true ∧ agrees br .bracket = true ∧
      agrees host .plain = true ∧ agrees digits .port = true then
    return ⟨sites, m, h.1, fun f => by cases f <;> first | exact h.2.1 | exact h.2.2.1 | exact h.2.2.2⟩
  else none

theorem VerifiedBody.total (body : VerifiedBody) (wire : Bytes) (width : wire.length < 2^64) :
    ∃ answer, Runs body.machine wire answer .entry :=
  authority_total body.machine body.checked wire width

end Vva.HttpRejection.Authority
