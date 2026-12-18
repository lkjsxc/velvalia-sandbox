import SemByteValidate
import ProofEvidence

/-! Canonical SEM_BYTE_1 packet decoder, exact requested selection, artifact
association and the typed obligation application.

Three inputs stay separate: the consumer's expected `Selection`, the
`QuotedArtifacts` read from selected files, and the untrusted `Packet`
proposal. The packet cannot define its own expected identity, trap anchor,
vocabulary, evidence kind or success inventory. Identities are compared as
exact byte strings; computing them faithfully is host trust. -/
namespace Vva.SemByte

open Vva.Evidence (Obligation ProofEvidence Claim Quantifiers)

/-! ## Closed records -/

inductive EntryProfile where
  | postSetupSysV
  deriving DecidableEq, Repr

inductive VocabularyTag where
  | checkedI64X86Frame
  deriving DecidableEq, Repr

inductive ObservableTag where
  | returnedOrLocatedOverflow
  deriving DecidableEq, Repr

structure Selection where
  irIdentity : List Nat
  functionId : Nat
  functionBytesIdentity : List Nat
  profile : EntryProfile
  vocabulary : VocabularyTag
  observable : ObservableTag
  deriving DecidableEq, Repr

structure QuotedArtifacts where
  irRows : List String
  irIdentity : List Nat
  imageIdentity : List Nat
  rxFileOffset : Nat
  rxVirtualBase : Nat
  rxFileLength : Nat
  functionFileOffset : Nat
  functionBytes : List Byte
  functionBytesIdentity : List Nat
  /-- Independently selected platform trap target, never taken from the packet. -/
  trapAnchor : Nat
  deriving DecidableEq, Repr

structure ImageSpan where
  imageIdentity : List Nat
  rxFileOffset : Nat
  rxVirtualBase : Nat
  rxFileLength : Nat
  functionFileOffset : Nat
  functionLength : Nat
  bodyOffset : Nat
  bodyLength : Nat
  trapAddress : Nat
  epilogueOffset : Nat
  deriving DecidableEq, Repr

structure SiteRecord where
  pc : Nat
  file : Nat
  line : Nat
  column : Nat
  add : Nat
  jno : Nat
  cold : Nat
  resume : Nat
  trapJmp : Nat
  dest : Reg
  deriving DecidableEq, Repr

structure CutRecord where
  cutId : Nat
  pc : Nat
  position : CutPosition
  locations : List (Option Loc)
  deriving DecidableEq, Repr

structure Packet where
  selection : Selection
  span : ImageSpan
  extent : Nat
  sites : List SiteRecord
  cuts : List CutRecord
  deriving DecidableEq, Repr

/-! ## Canonical lexer and parser

Tokens are nonempty runs of `[0-9A-Za-z_]` separated by exactly one space,
with no leading or trailing space and no other byte. Numbers are canonical
decimals below 2^64. Byte strings are a canonical length followed by exactly
twice that many lowercase hexadecimal digits. -/

abbrev Tok := List Nat

def tokenChar (c : Nat) : Bool :=
  (48 ≤ c && c ≤ 57) || (65 ≤ c && c ≤ 90) || (97 ≤ c && c ≤ 122) || c == 95

def lexAux : List Nat → Tok → List Tok → Option (List Tok)
  | [], cur, acc => if cur.isEmpty then none else some (cur.reverse :: acc).reverse
  | c :: rest, cur, acc =>
    if c == 32 then
      if cur.isEmpty then none else lexAux rest [] (cur.reverse :: acc)
    else if tokenChar c then lexAux rest (c :: cur) acc
    else none

def lex (packet : List Byte) : Option (List Tok) := lexAux (packet.map BitVec.toNat) [] []

abbrev Parse (α : Type) := List Tok → Option (α × List Tok)

def Parse.bind {α β : Type} (p : Parse α) (k : α → Parse β) : Parse β := fun ts =>
  match p ts with
  | some (a, rest) => k a rest
  | none => none

def Parse.pure {α : Type} (a : α) : Parse α := fun ts => some (a, ts)

def Parse.fail {α : Type} : Parse α := fun _ => none

instance : Monad Parse where
  pure := Parse.pure
  bind := Parse.bind

def ascii (s : String) : Tok := s.toList.map Char.toNat

def next : Parse Tok
  | t :: rest => some (t, rest)
  | [] => none

def word (s : String) : Parse Unit := fun ts =>
  match ts with
  | t :: rest => if t = ascii s then some ((), rest) else none
  | [] => none

def isDigit (c : Nat) : Bool := 48 ≤ c && c ≤ 57

def decimal (t : Tok) : Option Nat :=
  match t with
  | [] => none
  | [48] => some 0
  | 48 :: _ => none
  | _ =>
    if t.all isDigit then
      let n := t.foldl (fun n c => 10 * n + (c - 48)) 0
      if n < 2^64 then some n else none
    else none

def num : Parse Nat := fun ts =>
  match ts with
  | t :: rest => (decimal t).map (·, rest)
  | [] => none

def hexDigit (c : Nat) : Option Nat :=
  if 48 ≤ c && c ≤ 57 then some (c - 48)
  else if 97 ≤ c && c ≤ 102 then some (c - 87)
  else none

def hexBytes : Tok → Option (List Nat)
  | [] => some []
  | a :: b :: rest => do
    let x ← hexDigit a
    let y ← hexDigit b
    let tail ← hexBytes rest
    some ((16 * x + y) :: tail)
  | [_] => none

def bytesField : Parse (List Nat) := do
  let n ← num
  if n = 0 then
    word "x"
    pure []
  else do
    let t ← next
    match hexBytes t with
    | some bs => if bs.length = n then pure bs else Parse.fail
    | none => Parse.fail

def count {α : Type} (p : Parse α) : Nat → Parse (List α)
  | 0 => pure []
  | n + 1 => do
    let a ← p
    let rest ← count p n
    pure (a :: rest)

def register : Parse Reg := do
  let n ← num
  if h : n < 16 then pure ⟨n, h⟩ else Parse.fail

def location : Parse (Option Loc) := fun ts =>
  match ts with
  | t :: rest =>
    if t = ascii "none" then some (none, rest)
    else if t = ascii "reg" then (register rest).map fun (r, rest) => (some (.reg r), rest)
    else if t = ascii "frame" then
      match num rest with
      | some (d, rest) => if 0 < d then some (some (.frame d), rest) else none
      | none => none
    else none
  | [] => none

def position : Parse CutPosition := fun ts =>
  match ts with
  | t :: rest =>
    if t = ascii "body" then (num rest).map fun (a, rest) => (.body a, rest)
    else if t = ascii "trap" then (num rest).map fun (a, rest) => (.trap a, rest)
    else if t = ascii "returned" then some (.returned, rest)
    else none
  | [] => none

def selectionField : Parse Selection := do
  word "selection"
  let ir ← bytesField
  let fid ← num
  let fb ← bytesField
  word "post_setup_sysv"
  word "checked_i64_x86_frame_v1"
  word "returned_or_located_overflow_v1"
  pure ⟨ir, fid, fb, .postSetupSysV, .checkedI64X86Frame, .returnedOrLocatedOverflow⟩

def spanField : Parse ImageSpan := do
  word "image_span"
  let id ← bytesField
  let a ← num
  let b ← num
  let c ← num
  let d ← num
  let e ← num
  let f ← num
  let g ← num
  let h ← num
  let i ← num
  pure ⟨id, a, b, c, d, e, f, g, h, i⟩

def frameField : Parse Nat := do
  word "frame"
  let extent ← num
  word "0"
  pure extent

def siteRecord : Parse SiteRecord := do
  let pc ← num
  let file ← num
  let line ← num
  let column ← num
  let add ← num
  let jno ← num
  let cold ← num
  let resume ← num
  let trapJmp ← num
  let dest ← register
  pure ⟨pc, file, line, column, add, jno, cold, resume, trapJmp, dest⟩

def cutRecord : Parse CutRecord := do
  let cutId ← num
  let pc ← num
  let pos ← position
  let n ← num
  let locs ← count location n
  pure ⟨cutId, pc, pos, locs⟩

def packetParser : Parse Packet := do
  word "SEM_BYTE_1"
  let sel ← selectionField
  let span ← spanField
  let extent ← frameField
  word "sites"
  let ns ← num
  let sites ← count siteRecord ns
  word "cuts"
  let nc ← num
  let cuts ← count cutRecord nc
  word "END"
  pure ⟨sel, span, extent, sites, cuts⟩

/-- Exact decode: every token consumed, `END` last. -/
def parsePacket (packet : List Byte) : Option Packet := do
  let ts ← lex packet
  match packetParser ts with
  | some (p, []) => some p
  | _ => none

/-! ## Canonical encoder (for proposers; the binder never trusts it) -/

def encNat (n : Nat) : String := toString n

def hexChar (n : Nat) : Char := if n < 10 then Char.ofNat (48 + n) else Char.ofNat (87 + n)

def encBytes (bs : List Nat) : String :=
  if bs.isEmpty then "0 x"
  else encNat bs.length ++ " " ++ String.mk (bs.flatMap fun b => [hexChar (b / 16), hexChar (b % 16)])

def encLoc : Option Loc → String
  | none => "none"
  | some (.reg r) => "reg " ++ encNat r.val
  | some (.frame d) => "frame " ++ encNat d

def encPos : CutPosition → String
  | .body a => "body " ++ encNat a
  | .trap a => "trap " ++ encNat a
  | .returned => "returned"

def encodePacketTag (sourceBase : String) (p : Packet) : String :=
  let s := p.selection
  let sp := p.span
  let parts : List String :=
    ["SEM_BYTE_1", "selection", encBytes s.irIdentity, encNat s.functionId,
      encBytes s.functionBytesIdentity, "post_setup_sysv", "checked_i64_x86_frame_v1",
      "returned_or_located_overflow_v1",
      "image_span", encBytes sp.imageIdentity] ++
    ([sp.rxFileOffset, sp.rxVirtualBase, sp.rxFileLength, sp.functionFileOffset,
      sp.functionLength, sp.bodyOffset, sp.bodyLength, sp.trapAddress, sp.epilogueOffset].map encNat) ++
    ["frame", encNat p.extent, sourceBase, "sites", encNat p.sites.length] ++
    (p.sites.map fun r => " ".intercalate
      ([r.pc, r.file, r.line, r.column, r.add, r.jno, r.cold, r.resume, r.trapJmp, r.dest.val].map encNat)) ++
    ["cuts", encNat p.cuts.length] ++
    (p.cuts.map fun c => " ".intercalate
      ([encNat c.cutId, encNat c.pc, encPos c.position, encNat c.locations.length] ++
        c.locations.map encLoc)) ++
    ["END"]
  " ".intercalate parts

def encodePacket (p : Packet) : String := encodePacketTag "0" p

def packetBytes (s : String) : List Byte := s.toList.map fun c => BitVec.ofNat 8 c.toNat

/-! ## Prologue shape: post-setup boundary, frame extent and trap anchor -/

def prologueLength : Nat := 81

/-- The exact 81-byte stack-guard/frame-setup template with holes for the
guard size, the runtime grow call, the stack-overflow line/file immediates,
the trap jump displacement and the frame extent. -/
def prologueTemplate : List (Option Nat) :=
  [some 0x49, some 0x89, some 0xe3, some 0xb8, none, none, none, none,
   some 0x49, some 0x29, some 0xc3, some 0x0f, some 0x82, some 0x1e, some 0, some 0, some 0,
   some 0x4d, some 0x39, some 0xeb, some 0x0f, some 0x83, some 0x2b, some 0, some 0, some 0,
   some 0x48, some 0x8d, some 0x05, some 0x05, some 0, some 0, some 0,
   some 0xe9, none, none, none, none,
   some 0x48, some 0x85, some 0xc0, some 0x0f, some 0x85, some 0x16, some 0, some 0, some 0,
   some 0x41, some 0xbe, none, none, none, none,
   some 0x41, some 0xbf, none, none, none, none,
   some 0xb8, some 0x08, some 0, some 0, some 0,
   some 0xe9, none, none, none, none,
   some 0x55, some 0x48, some 0x89, some 0xe5, some 0xb8, none, none, none, none,
   some 0x48, some 0x29, some 0xc4]

def matchesTemplate : List (Option Nat) → List Byte → Bool
  | [], _ => true
  | some t :: ts, b :: bs => b.toNat == t && matchesTemplate ts bs
  | none :: ts, _ :: bs => matchesTemplate ts bs
  | _ :: _, [] => false

def u32At (bs : List Byte) (i : Nat) : Nat :=
  u32 (bs.getD i 0) (bs.getD (i+1) 0) (bs.getD (i+2) 0) (bs.getD (i+3) 0)

def s32At (bs : List Byte) (i : Nat) : Int :=
  s32 (bs.getD i 0) (bs.getD (i+1) 0) (bs.getD (i+2) 0) (bs.getD (i+3) 0)

def prologueExtent (bs : List Byte) : Nat := u32At bs 74
def prologueGuard (bs : List Byte) : Nat := u32At bs 4

/-- Target of the stack-overflow trap jump in the selected prologue. -/
def prologueTrap (functionVA : Nat) (bs : List Byte) : Int := (functionVA + 69 : Int) + s32At bs 65

def PrologueShape (bs : List Byte) (extent : Nat) : Prop :=
  matchesTemplate prologueTemplate bs = true ∧ prologueLength ≤ bs.length ∧
  prologueExtent bs = extent ∧ prologueGuard bs = extent + 16 ∧ extent % 16 = 0 ∧ 0 < extent

instance (bs : List Byte) (extent : Nat) : Decidable (PrologueShape bs extent) := by
  unfold PrologueShape; infer_instance

/-! ## Binding -/

inductive BindFailure where
  | malformedPacket
  | selectedIdentityMismatch
  | unsupportedFragment
  | sourceCensusMismatch
  | imageSpanMismatch
  | frameMismatch
  | trapAnchorMismatch
  | invalidInstructionBoundary
  | storageMismatch
  | guardMismatch
  | terminalMismatch
  deriving DecidableEq, Repr

inductive BindResult where
  | accepted
  | refused (failure : BindFailure)
  deriving DecidableEq, Repr

structure Binding where
  rows : List String
  functionId : Nat
  image : Image
  plan : Plan
  deriving DecidableEq, Repr

def functionVA (q : QuotedArtifacts) : Nat := q.rxVirtualBase + (q.functionFileOffset - q.rxFileOffset)

def SelectionOK (expected : Selection) (quoted : QuotedArtifacts) (p : Packet) : Prop :=
  p.selection = expected ∧ quoted.irIdentity = expected.irIdentity ∧
  quoted.functionBytesIdentity = expected.functionBytesIdentity

def kindMatches : CutKind → CutPosition → Bool
  | .running, .body _ => true
  | .trap, .trap _ => true
  | .returned _, .returned => true
  | _, _ => false

/-- Additions in source-PC order with their independently decoded metadata. -/
def siteCensus (f : Function) : List Site :=
  (sourceCuts f).filterMap fun q =>
    match q.kind with
    | .trap => f.sites[q.pc]?
    | _ => none

def siteKey (s : Site) : Nat × Nat × Nat × Nat := (s.pc, s.file, s.line, s.column)
def recordKey (r : SiteRecord) : Nat × Nat × Nat × Nat := (r.pc, r.file, r.line, r.column)

def CensusOK (f : Function) (p : Packet) : Prop :=
  p.cuts.map (fun c => (c.cutId, c.pc)) = (sourceCuts f).map (fun q => (q.cutId, q.pc)) ∧
  ((p.cuts.zip (sourceCuts f)).all fun (c, q) => kindMatches q.kind c.position) = true ∧
  p.sites.map recordKey = (siteCensus f).map siteKey

def SpanOK (quoted : QuotedArtifacts) (p : Packet) : Prop :=
  let s := p.span
  s.imageIdentity = quoted.imageIdentity ∧ s.rxFileOffset = quoted.rxFileOffset ∧
  s.rxVirtualBase = quoted.rxVirtualBase ∧ s.rxFileLength = quoted.rxFileLength ∧
  s.functionFileOffset = quoted.functionFileOffset ∧ s.functionLength = quoted.functionBytes.length ∧
  s.bodyOffset = prologueLength ∧ s.bodyOffset + s.bodyLength = s.functionLength ∧
  s.epilogueOffset + 5 = s.bodyLength ∧
  quoted.rxFileOffset ≤ quoted.functionFileOffset ∧
  quoted.functionFileOffset + quoted.functionBytes.length ≤ quoted.rxFileOffset + quoted.rxFileLength ∧
  functionVA quoted + quoted.functionBytes.length + 16 < 2^64

def TrapOK (quoted : QuotedArtifacts) (p : Packet) : Prop :=
  p.span.trapAddress = quoted.trapAnchor ∧
  prologueTrap (functionVA quoted) quoted.functionBytes = quoted.trapAnchor

def imageOf (quoted : QuotedArtifacts) (p : Packet) : Image :=
  ⟨quoted.functionBytes.drop prologueLength, functionVA quoted + prologueLength, p.extent,
    quoted.trapAnchor, p.span.epilogueOffset⟩

/-- The guard site is the independently decoded census site, never the packet's. -/
def regionOf (base : Nat) (r : SiteRecord) (site : Site) : GuardRegion :=
  ⟨base + r.add, base + r.jno, base + r.cold, base + r.resume, base + r.trapJmp, r.dest, site⟩

def planOf (base : Nat) (f : Function) (p : Packet) : Plan :=
  ⟨p.cuts.map (fun c => ⟨c.cutId, c.position, c.locations⟩),
    (p.sites.zip (siteCensus f)).map fun (r, site) => regionOf base r site⟩

instance (e : Selection) (q : QuotedArtifacts) (p : Packet) : Decidable (SelectionOK e q p) := by
  unfold SelectionOK; infer_instance
instance (f : Function) (p : Packet) : Decidable (CensusOK f p) := by
  unfold CensusOK; infer_instance
instance (q : QuotedArtifacts) (p : Packet) : Decidable (SpanOK q p) := by
  unfold SpanOK; infer_instance
instance (q : QuotedArtifacts) (p : Packet) : Decidable (TrapOK q p) := by
  unfold TrapOK; infer_instance

/-- Staged binding with closed diagnostics. Semantic validation is separate. -/
def bindStage (expected : Selection) (quoted : QuotedArtifacts) (packet : List Byte) :
    Except BindFailure Binding :=
  match parsePacket packet with
  | none => .error .malformedPacket
  | some p =>
    if ¬ SelectionOK expected quoted p then .error .selectedIdentityMismatch else
    match decodeFunction quoted.irRows expected.functionId with
    | none => .error .unsupportedFragment
    | some f =>
      if ¬ supportedB f = true then .error .unsupportedFragment else
      if ¬ CensusOK f p then .error .sourceCensusMismatch else
      if ¬ SpanOK quoted p then .error .imageSpanMismatch else
      if ¬ PrologueShape quoted.functionBytes p.extent then .error .frameMismatch else
      if ¬ TrapOK quoted p then .error .trapAnchorMismatch else
      if (decode (imageOf quoted p)).isNone then .error .invalidInstructionBoundary else
      .ok ⟨quoted.irRows, expected.functionId, imageOf quoted p,
        planOf (functionVA quoted + prologueLength) f p⟩

def bindPacket (expected : Selection) (quoted : QuotedArtifacts) (packet : List Byte) :
    Option Binding :=
  match bindStage expected quoted packet with
  | .ok b => some b
  | .error _ => none

/-- Which cut the semantic validator refused, as a closed class. -/
def failureAt (f : Function) (image : Image) (code : Code) :
    VState → List GuardedCut → List BoundCut → Option BindFailure
  | st, [], [] => if st.regions.isEmpty then none else some .guardMismatch
  | st, q :: qs, c :: cs =>
    match checkCut f image code st q c with
    | some st' => failureAt f image code st' qs cs
    | none =>
      match q.kind with
      | .running => if q.guards = st.guards then some .storageMismatch else some .guardMismatch
      | .trap => some .guardMismatch
      | .returned _ => some .terminalMismatch
  | _, _, _ => some .sourceCensusMismatch

def checkPacket (expected : Selection) (quoted : QuotedArtifacts) (packet : List Byte) : BindResult :=
  match bindStage expected quoted packet with
  | .error e => .refused e
  | .ok b =>
    if validateIR b.rows b.functionId b.image b.plan then .accepted
    else
      match decodeFunction b.rows b.functionId, decode b.image with
      | some f, some code =>
        match failureAt f b.image code ⟨Sym.init b.image, [], none, b.plan.guards⟩ (sourceCuts f) b.plan.cuts with
        | some e => .refused e
        | none => .refused .sourceCensusMismatch
      | _, _ => .refused .unsupportedFragment

/-- Exact selected identities, quoted rows and bytes, address/frame/site/cut
census and artifact associations established by `bindPacket`. -/
structure BoundData (expected : Selection) (quoted : QuotedArtifacts) (binding : Binding) : Prop where
  identity : quoted.irIdentity = expected.irIdentity ∧
    quoted.functionBytesIdentity = expected.functionBytesIdentity
  rows : binding.rows = quoted.irRows
  functionId : binding.functionId = expected.functionId
  census : ∃ f, decodeFunction quoted.irRows expected.functionId = some f ∧ Supported f ∧
    binding.plan.cuts.map BoundCut.cutId = (sourceCuts f).map GuardedCut.cutId ∧
    binding.plan.guards.map (fun g => siteKey g.site) = (siteCensus f).map siteKey
  bytes : binding.image.bytes = quoted.functionBytes.drop prologueLength
  base : binding.image.base = functionVA quoted + prologueLength
  within : quoted.rxFileOffset ≤ quoted.functionFileOffset ∧
    quoted.functionFileOffset + quoted.functionBytes.length ≤ quoted.rxFileOffset + quoted.rxFileLength
  frame : PrologueShape quoted.functionBytes binding.image.frameBytes
  trap : binding.image.trap = quoted.trapAnchor ∧
    prologueTrap (functionVA quoted) quoted.functionBytes = quoted.trapAnchor
  decoded : ∃ code, decode binding.image = some code

theorem site_keys {f : Function} {p : Packet} (base : Nat)
    (keys : p.sites.map recordKey = (siteCensus f).map siteKey) :
    ((p.sites.zip (siteCensus f)).map fun (r, site) => regionOf base r site).map
      (fun g => siteKey g.site) = (siteCensus f).map siteKey := by
  have len : (siteCensus f).length ≤ p.sites.length := by
    have := congrArg List.length keys
    simp only [List.length_map] at this
    omega
  have : ((p.sites.zip (siteCensus f)).map fun (r, site) => regionOf base r site).map
      (fun g => siteKey g.site) = ((p.sites.zip (siteCensus f)).map Prod.snd).map siteKey := by
    simp [List.map_map, Function.comp_def, regionOf]
  rw [this, List.map_snd_zip len]

theorem bind_packet_sound
    (expected : Selection) (quoted : QuotedArtifacts)
    (packet : List Byte) (binding : Binding)
    (accepted : bindPacket expected quoted packet = some binding) :
    BoundData expected quoted binding := by
  unfold bindPacket bindStage at accepted
  split at accepted
  · rename_i b hb
    split at hb
    · contradiction
    · rename_i p _
      split at hb
      · contradiction
      · rename_i sel
        split at hb
        · contradiction
        · rename_i f hf
          split at hb; · contradiction
          rename_i sup
          split at hb; · contradiction
          rename_i cen
          split at hb; · contradiction
          rename_i span
          split at hb; · contradiction
          rename_i shape
          split at hb; · contradiction
          rename_i trap
          split at hb; · contradiction
          rename_i dec
          cases hb
          cases accepted
          simp only [Decidable.not_not] at sel sup cen span shape trap
          obtain ⟨_, irId, fbId⟩ := sel
          obtain ⟨ids, _, keys⟩ := cen
          obtain ⟨_, _, _, _, _, _, _, _, _, lo, hi, _⟩ := span
          refine ⟨⟨irId, fbId⟩, rfl, rfl, ⟨f, hf, sup, ?_, site_keys _ keys⟩, rfl, rfl, ⟨lo, hi⟩,
            shape, ⟨rfl, trap.2⟩, ?_⟩
          · simp only [planOf, List.map_map]
            have := congrArg (List.map Prod.fst) ids
            simpa [List.map_map, Function.comp_def] using this
          · show ∃ code, decode (imageOf quoted p) = some code
            cases h : decode (imageOf quoted p) with
            | none => simp [h] at dec
            | some code => exact ⟨code, rfl⟩
  · contradiction

/-! ## Typed obligation -/

/-- The selected universal statements under the explicit `Entry` premise:
termination with a refining terminal, every terminal execution refines, and
every live cut reached by any execution holds the source values. -/
def SemByteStatement (rows : List String) (functionId : Nat) (image : Image) (plan : Plan) : Prop :=
  ∃ f code,
    decodeFunction rows functionId = some f ∧
    decode image = some code ∧
    (∀ (args : Fin f.params → Word) (frame : Frame) (initial : Machine),
      Entry frame image f args initial →
      ∃ final, Vva.LowerMachine.Trace (step image code) initial final ∧ Terminal final ∧
        RefinesTerminal frame image f args initial final) ∧
    (∀ (args : Fin f.params → Word) (frame : Frame) (initial observed : Machine),
      Entry frame image f args initial →
      Vva.LowerMachine.Trace (step image code) initial observed → Terminal observed →
      RefinesTerminal frame image f args initial observed) ∧
    (∀ (args : Fin f.params → Word) (frame : Frame) (initial observed : Machine),
      Entry frame image f args initial →
      ∀ q ∈ sourceCuts f, ∀ c, cutFor plan q = some c →
        PathHolds (snapshot frame initial) q.guards →
        Vva.LowerMachine.Trace (step image code) initial observed →
        AtCut c observed → CutStorage f (snapshot frame initial) q c observed)

def SemByteClaim (expected : Selection) (quoted : QuotedArtifacts) (binding : Binding) : Prop :=
  BoundData expected quoted binding ∧
    SemByteStatement binding.rows binding.functionId binding.image binding.plan

/-- The universal argument count is the parameter count of the function the
consumer decodes from the quoted IR at the expected ordinal, never a producer
field. If that function does not decode, the description names no domain. -/
def semByteQuantifiers (expected : Selection) (quoted : QuotedArtifacts) : Quantifiers :=
  match decodeFunction quoted.irRows expected.functionId with
  | some f => .universal f.params (.words 64) true
  | none => .unselected

def semByteObligation (expected : Selection) (quoted : QuotedArtifacts) (binding : Binding) :
    Obligation where
  version := 1
  selection := expected.irIdentity ++ [0] ++ expected.functionBytesIdentity
  functionId := expected.functionId
  projection := .semByteWholeFunctionLocated
  vocabulary := .checkedI64X86Frame
  claim := .semByteRefinement
  quantifiers := semByteQuantifiers expected quoted
  observable := .returnedOrLocatedOverflowWithFrame
  premises := [.entryAfterSetup, .admittedSelection]
  artifacts := [⟨.canonicalIR, quoted.irIdentity⟩, ⟨.functionBytes, quoted.functionBytesIdentity⟩,
    ⟨.image, quoted.imageIdentity⟩]
  statement := SemByteClaim expected quoted binding

theorem statement_of_valid {rows functionId image plan}
    (accepted : validateIR rows functionId image plan = true) :
    SemByteStatement rows functionId image plan := by
  obtain ⟨f, code, hf, hc, sel⟩ := selected_refinement rows functionId image plan accepted
  obtain ⟨f', code', hf', hc', every⟩ := every_terminal_execution rows functionId image plan accepted
  obtain ⟨f'', code'', hf'', hc'', cuts⟩ := every_execution_at_cut rows functionId image plan accepted
  rw [hf] at hf' hf''
  rw [hc] at hc' hc''
  cases hf'; cases hf''; cases hc'; cases hc''
  exact ⟨f, code, hf, hc, sel, every, cuts⟩

theorem bound_refinement
    (expected : Selection) (quoted : QuotedArtifacts)
    (packet : List Byte) (binding : Binding)
    (bound : bindPacket expected quoted packet = some binding)
    (checked :
      validateIR binding.rows binding.functionId binding.image binding.plan = true) :
    ProofEvidence (semByteObligation expected quoted binding) :=
  ⟨⟨bind_packet_sound expected quoted packet binding bound, statement_of_valid checked⟩⟩

/-- Evidence fixes the metadata to the claim: the universal count is the
`params` of the very function whose `Fin params → Word` arguments the claim
quantifies over. -/
theorem evidence_arity {expected : Selection} {quoted : QuotedArtifacts} {binding : Binding}
    (ev : ProofEvidence (semByteObligation expected quoted binding)) :
    ∃ f, decodeFunction quoted.irRows expected.functionId = some f ∧
      decodeFunction binding.rows binding.functionId = some f ∧
      (semByteObligation expected quoted binding).quantifiers = .universal f.params (.words 64) true := by
  obtain ⟨bound, _⟩ := ev.proof
  obtain ⟨f, hf, _⟩ := bound.census
  refine ⟨f, hf, ?_, ?_⟩
  · rw [bound.rows, bound.functionId]; exact hf
  · show semByteQuantifiers expected quoted = _
    simp only [semByteQuantifiers, hf]

/-- A selection that does not decode has no domain and admits no evidence. -/
theorem undecoded_no_evidence {expected : Selection} {quoted : QuotedArtifacts} (binding : Binding)
    (none_ : decodeFunction quoted.irRows expected.functionId = none) :
    (semByteObligation expected quoted binding).quantifiers = .unselected ∧
      ¬ ProofEvidence (semByteObligation expected quoted binding) := by
  refine ⟨?_, fun ev => ?_⟩
  · show semByteQuantifiers expected quoted = _
    simp only [semByteQuantifiers, none_]
  · obtain ⟨bound, _⟩ := ev.proof
    obtain ⟨f, hf, _⟩ := bound.census
    rw [none_] at hf
    exact Option.noConfusion hf

theorem check_packet_accepted {expected quoted packet}
    (h : checkPacket expected quoted packet = .accepted) :
    ∃ binding, bindPacket expected quoted packet = some binding ∧
      ProofEvidence (semByteObligation expected quoted binding) := by
  unfold checkPacket at h
  split at h
  · contradiction
  · rename_i b hb
    split at h
    · rename_i valid
      have bound : bindPacket expected quoted packet = some b := by simp [bindPacket, hb]
      exact ⟨b, bound, bound_refinement _ _ _ _ bound valid⟩
    · split at h <;> (try split at h) <;> contradiction

end Vva.SemByte
