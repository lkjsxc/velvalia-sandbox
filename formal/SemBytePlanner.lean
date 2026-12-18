import SemByteBindings

/-! An untrusted plan proposer. Nothing here is trusted: `validateIR`
re-derives the source census, symbolically executes the decoded bytes and
checks every proposed position, location and guard region independently.
The planner only searches for native positions where every live source
scalar is visible, and collects the ADD/JNO/cold-arm regions in order. -/
namespace Vva.SemByte.Planner

open Vva.SemByte

def slotDistances (image : Image) : List Nat :=
  (List.range (image.frameBytes / 8)).map fun k => 8 * (k + 1)

def locate (image : Image) (sym : Sym) (v : Expr) : Option Loc :=
  match (List.finRange 16).find? (fun r => sym.regs r == v) with
  | some r => some (.reg r)
  | none => ((slotDistances image).find? (fun d => sym.cells d == v)).map .frame

def locations (f : Function) (image : Image) (q : GuardedCut) (sym : Sym) : Option (List (Option Loc)) :=
  let live := liveSet f q
  (List.range q.slots.length).mapM fun i =>
    if i ∈ live then
      match get q.slots i with
      | none => some none
      | some v => (locate image sym v.2).map some
    else some none

def isAdd : Op → Bool
  | .add _ _ => true
  | _ => false

/-- Advance through plain moves until every live scalar is visible. -/
def settle (f : Function) (image : Image) (code : Code) (q : GuardedCut) :
    Nat → Sym → Option (Sym × List (Option Loc))
  | fuel, sym =>
    match locations f image q sym with
    | some ls => some (sym, ls)
    | none =>
      match fuel with
      | 0 => none
      | fuel + 1 =>
        match fetch code sym.pc with
        | some n => if isAdd n.op then none else (symStep image n sym).bind (settle f image code q fuel)
        | none => none

/-- Walk forward to the next checked ADD and read its guard region. -/
def nextAdd (image : Image) (code : Code) : Nat → Sym → Option (Sym × Node)
  | 0, _ => none
  | fuel + 1, sym =>
    match fetch code sym.pc with
    | some n => if isAdd n.op then some (sym, n) else (symStep image n sym).bind (nextAdd image code fuel)
    | none => none

def region (code : Code) (a : Node) (site : Site) : Option GuardRegion := do
  let j ← fetch code a.next
  let c1 ← fetch code j.next
  let c2 ← fetch code c1.next
  let c3 ← fetch code c2.next
  let dest ← match a.op with | .add d _ => some d | _ => none
  let resume ← match j.op with | .jcc _ t => some t | _ => none
  some ⟨a.addr, j.addr, c1.addr, resume, c3.next, dest, site⟩

structure PState where
  nat : Sym
  guards : List Guard
  cuts : List BoundCut
  regions : List GuardRegion

def stepCut (f : Function) (image : Image) (code : Code) (st : PState) (q : GuardedCut) :
    Option PState :=
  let fuel := fuelOf code
  match q.kind with
  | .running =>
    if q.guards = st.guards then do
      let (n, ls) ← settle f image code q fuel st.nat
      some ⟨n, q.guards, st.cuts ++ [⟨q.cutId, .body n.pc, ls⟩], st.regions⟩
    else do
      let gd ← q.guards.getLast?
      let (n1, a) ← nextAdd image code fuel st.nat
      let site ← f.sites[(q.pc - 1)]?
      let g ← region code a site
      let n2 : Sym := ⟨g.resume, upd n1.regs g.dest (.add64 gd.left gd.right), n1.cells⟩
      let (n3, ls) ← settle f image code q fuel n2
      some ⟨n3, q.guards, st.cuts ++ [⟨q.cutId, .body n3.pc, ls⟩], st.regions ++ [g]⟩
  | .trap =>
    some { st with cuts := st.cuts ++ [⟨q.cutId, .trap image.trap, List.replicate q.slots.length none⟩] }
  | .returned _ =>
    some { st with cuts := st.cuts ++ [⟨q.cutId, .returned, List.replicate q.slots.length none⟩] }

/-- Propose a plan, or `none` when the search fails (validation still decides). -/
def propose (rows : List String) (functionId : Nat) (image : Image) : Option Plan := do
  let f ← decodeFunction rows functionId
  let code ← decode image
  let st ← (sourceCuts f).foldlM (stepCut f image code) ⟨Sym.init image, [], [], []⟩
  some ⟨st.cuts, st.regions⟩

/-- Propose a canonical packet for the expected selection and quoted
artifacts. The binder and validator re-check everything it says. -/
def proposePacket (expected : Selection) (quoted : QuotedArtifacts) : Option Packet := do
  let f ← decodeFunction quoted.irRows expected.functionId
  let fva := functionVA quoted
  let bodyVA := fva + prologueLength
  let bytes := quoted.functionBytes
  let extent := prologueExtent bytes
  let bodyLength := bytes.length - prologueLength
  let image : Image := ⟨bytes.drop prologueLength, bodyVA, extent, quoted.trapAnchor, bodyLength - 5⟩
  let plan ← propose quoted.irRows expected.functionId image
  let span : ImageSpan := ⟨quoted.imageIdentity, quoted.rxFileOffset, quoted.rxVirtualBase,
    quoted.rxFileLength, quoted.functionFileOffset, bytes.length, prologueLength, bodyLength,
    quoted.trapAnchor, bodyLength - 5⟩
  let sites := plan.guards.map fun g =>
    (⟨g.site.pc, g.site.file, g.site.line, g.site.column, g.addPC - bodyVA, g.jnoPC - bodyVA,
      g.coldPC - bodyVA, g.resume - bodyVA, g.trapJmpPC - bodyVA, g.dest⟩ : SiteRecord)
  let cuts := (plan.cuts.zip (sourceCuts f)).map fun (c, q) =>
    (⟨c.cutId, q.pc, c.position, c.locations⟩ : CutRecord)
  some ⟨expected, span, extent, sites, cuts⟩

end Vva.SemByte.Planner
