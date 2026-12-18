import SemByteConcrete
import SemBytePlanner
import SemByteFixtureData

/-! Fixed positive and negative control bundles. Each capitalized proposition
is a fixed conjunction of the mandatory cases, compiled against the
current-run generated fixture module (`SemByteFixtureData`, quoted from
`formal/sem-byte/fixtures`). The fixtures are UNTRUSTED local captures of
hand-authored sources, not Astra's production capture.

Semantic mutants patch actual decoded instructions of real captured bodies,
exhibit a concrete decoded wrong terminal trace, and refuse every plan
through `counterexample_refuses` (via `refutes_sound`). -/
namespace Vva.SemByte

open Vva.SemByte.Fixtures
open Vva.Evidence (Obligation ProofEvidence Claim AdmissionEvidence Evidence AcceptsRefinement)

set_option maxRecDepth 100000
set_option maxHeartbeats 0

/-! ## Fixture vocabulary -/

def rows : List String := SemByteRows.rows

def patch (bs : List Byte) : List (Nat × Nat) → List Byte
  | [] => bs
  | (i, v) :: rest => patch (bs.set i (BitVec.ofNat 8 v)) rest

def bodyOf (q : QuotedArtifacts) : List Byte := q.functionBytes.drop prologueLength

def imageWith (q : QuotedArtifacts) (body : List Byte) : Image :=
  ⟨body, functionVA q + prologueLength, prologueExtent q.functionBytes, q.trapAnchor, body.length - 5⟩

def patched (q : QuotedArtifacts) (ps : List (Nat × Nat)) : Image := imageWith q (patch (bodyOf q) ps)

def quotedWith (q : QuotedArtifacts) (ps : List (Nat × Nat)) : QuotedArtifacts :=
  { q with functionBytes := q.functionBytes.take prologueLength ++ patch (bodyOf q) ps }

def editPacket (s : String) (g : Packet → Packet) : List Byte :=
  match parsePacket (packetBytes s) with
  | some p => packetBytes (encodePacket (g p))
  | none => []

def w64 (n : Nat) : Word := BitVec.ofNat 64 n
def maxW : Word := w64 (2^63 - 1)
def minW : Word := w64 (2^63)
def negOne : Word := w64 (2^64 - 1)

def savedA : List (Reg × Word) :=
  [(rbx, w64 0x1111111111111111), (r14, w64 0x2222222222222222), (r15, w64 0x3333333333333333)]
def savedB : List (Reg × Word) :=
  [(rbx, w64 0x0123456789abcdef), (r14, w64 0x0fedcba987654321), (r15, w64 0x5555aaaa5555aaaa)]

def mach (img : Image) (args : List Word) (saved : List (Reg × Word) := savedA)
    (cells : List (Nat × Word) := []) : Machine :=
  mkMachine img (stdFrame img) args saved cells

def fuel : Nat := 400

def observed (img : Image) (m : Machine) : Machine := run img ((decode img).getD []) fuel m

abbrev agrees (fid : Nat) (img : Image) (m : Machine) (e : SourceExit) : Prop :=
  agreesB rows fid img (stdFrame img) m fuel e = true

abbrev refutes (fid : Nat) (img : Image) (m : Machine) : Prop :=
  refutesB rows fid img (stdFrame img) m fuel = true

theorem refuted {fid img m} (h : refutes fid img m) : ∀ plan, validateIR rows fid img plan = false :=
  refutes_sound h

def replaceRow (rs : List String) (old new : String) : List String :=
  rs.map fun r => if r = old then new else r

def withRows (q : QuotedArtifacts) (rs : List String) : QuotedArtifacts := { q with irRows := rs }

/-- The header row of the function at a numeric ordinal of a quoted IR file. -/
def headerAt (rs : List String) (ordinal : Nat) : Option String := do
  let table ← Bundle.parse rs
  let header :: _ ← table.bodies[ordinal]? | none
  return header

def selections : List Selection :=
  [add2_selection, pick_a_selection, pick_b_selection, pressure_selection, pressure_sum_selection]

/-! ### Located metadata fixture (blueprint §3.1)

Derived from the add2 capture: the quoted IR gives `add2` the nonzero default
file 1 (`fn ... file 1`) and its addition the per-operation override `@2/`,
and the captured body's cold arm loads the effective file into R15 (body
offset 40). The add2 identities are kept: the Lean model never recomputes
host SHA-256, so this fixture qualifies the reader, binder and validator, not
host identity. -/
def addHeader : String := "fn \"add2\" 2 3"
def addRow : String := "@5:5 binary 4 \"+\" 2 3"
def locatedRows (header add : String) : List String :=
  replaceRow (replaceRow rows addHeader header) addRow add
def overrideRows : List String := locatedRows "fn \"add2\" 2 3 file 1" "@2/5:5 binary 4 \"+\" 2 3"
def defaultRows : List String := locatedRows "fn \"add2\" 2 3 file 1" addRow
def fileImage (file : Nat) : Image := patched add2_quoted [(40, file)]
def fileQuoted (rs : List String) (file : Nat) : QuotedArtifacts :=
  withRows (quotedWith add2_quoted [(40, file)]) rs
def filePacket (file : Nat) : List Byte :=
  editPacket add2_packet fun p => { p with sites := p.sites.map fun s => { s with file := file } }
def fileSite (file : Nat) : Site := ⟨0, 2, file, 5, 5⟩

def addImage : Image := patched add2_quoted []
def sumImage : Image := patched pressure_sum_quoted []
def pickAImage : Image := patched pick_a_quoted []

/-- add2's only addition site, independently read from the IR rows. -/
def addSite : Site := ⟨0, 2, 0, 5, 5⟩
/-- pressure_sum's seven addition sites in source-PC order. -/
def sumSite (k : Nat) : Site := ⟨9, 10 + 2 * k, 0, 62, 5⟩

/-! ## Positive controls -/

def PositiveControls : Prop :=
  -- Fixed census: each label's expected selection (built from the reviewed
  -- census, not from its capture) is the IR function of that name and shape;
  -- the five ordinals and the five function-byte identities are distinct.
  headerAt rows add2_selection.functionId = some "fn \"add2\" 2 3" ∧
  headerAt rows pick_a_selection.functionId = some "fn \"pick_a\" 2 3" ∧
  headerAt rows pick_b_selection.functionId = some "fn \"pick_b\" 2 3" ∧
  headerAt rows pressure_selection.functionId = some "fn \"pressure\" 4 3" ∧
  headerAt rows pressure_sum_selection.functionId = some "fn \"pressure_sum\" 4 3" ∧
  (selections.map Selection.functionId).Nodup ∧
  (selections.map Selection.functionBytesIdentity).Nodup ∧
  -- Typed bound universal evidence with satisfiable entry.
  BoundPositive pressure_selection pressure_quoted (packetBytes pressure_packet) ∧
  BoundPositive add2_selection add2_quoted (packetBytes add2_packet) ∧
  BoundPositive pressure_sum_selection pressure_sum_quoted (packetBytes pressure_sum_packet) ∧
  BoundPositive pick_a_selection pick_a_quoted (packetBytes pick_a_packet) ∧
  BoundPositive pick_b_selection pick_b_quoted (packetBytes pick_b_packet) ∧
  -- Actual destinations, including non-RAX allocations.
  (bindPacket add2_selection add2_quoted (packetBytes add2_packet)).map
      (fun b => b.plan.guards.map GuardRegion.dest) = some [8] ∧
  (bindPacket pressure_sum_selection pressure_sum_quoted (packetBytes pressure_sum_packet)).map
      (fun b => b.plan.guards.map GuardRegion.dest) = some [6, 6, 6, rax, 8, 8, 8] ∧
  -- Isolated checked add: normal, overflow, signed versus unsigned.
  agrees 0 addImage (mach addImage [w64 7, w64 2]) (.returned (w64 9)) ∧
  agrees 0 addImage (mach addImage [maxW, w64 1]) (.overflow addSite) ∧
  agrees 0 addImage (mach addImage [minW, negOne]) (.overflow addSite) ∧
  agrees 0 addImage (mach addImage [maxW, w64 0]) (.returned maxW) ∧
  agrees 0 addImage (mach addImage [minW, w64 0]) (.returned minW) ∧
  agrees 0 addImage (mach addImage [negOne, w64 1]) (.returned (w64 0)) ∧
  -- pressure_sum first-overflow partition.
  agrees 9 sumImage (mach sumImage [maxW, w64 1, w64 0, w64 0]) (.overflow (sumSite 0)) ∧
  agrees 9 sumImage (mach sumImage [maxW, w64 0, w64 1, w64 0]) (.overflow (sumSite 1)) ∧
  agrees 9 sumImage (mach sumImage [maxW, w64 0, w64 0, w64 1]) (.overflow (sumSite 2)) ∧
  agrees 9 sumImage (mach sumImage [w64 (2^63 - 5), w64 0, w64 0, w64 0]) (.overflow (sumSite 3)) ∧
  agrees 9 sumImage (mach sumImage [w64 (2^63 - 11), w64 0, w64 0, w64 0]) (.overflow (sumSite 4)) ∧
  agrees 9 sumImage (mach sumImage [w64 (2^63 - 18), w64 0, w64 0, w64 0]) (.overflow (sumSite 5)) ∧
  agrees 9 sumImage (mach sumImage [w64 (2^63 - 26), w64 0, w64 0, w64 0]) (.overflow (sumSite 6)) ∧
  agrees 9 sumImage (mach sumImage [w64 (2^63 - 27), w64 0, w64 0, w64 0]) (.returned maxW) ∧
  agrees 9 sumImage (mach sumImage [w64 1, w64 2, w64 3, w64 4]) (.returned (w64 36)) ∧
  -- Normal restoration under two different nonzero saved-register valuations.
  agrees 9 sumImage (mach sumImage [w64 1, w64 2, w64 3, w64 4] savedB) (.returned (w64 36)) ∧
  agrees 0 addImage (mach addImage [w64 7, w64 2] savedB) (.returned (w64 9)) ∧
  -- Located metadata: a nonzero per-operation override and a nonzero default
  -- file, each bound with typed evidence; default and override stay distinct.
  BoundPositive add2_selection (fileQuoted overrideRows 2) (filePacket 2) ∧
  BoundPositive add2_selection (fileQuoted defaultRows 1) (filePacket 1) ∧
  (decodeFunction overrideRows 0).map (fun f => (f.defaultFile, f.fileOverrides, siteCensus f)) =
    some (1, [none, none, some 2, none, none, none], [fileSite 2]) ∧
  (decodeFunction defaultRows 0).map (fun f => (f.defaultFile, f.fileOverrides, siteCensus f)) =
    some (1, [none, none, none, none, none, none], [fileSite 1]) ∧
  (decodeFunction (locatedRows addHeader "@0/5:5 binary 4 \"+\" 2 3") 0).map (fun f => (f.defaultFile, f.fileOverrides)) =
    some (0, [none, none, some 0, none, none, none]) ∧
  agreesB overrideRows 0 (fileImage 2) (stdFrame (fileImage 2)) (mach (fileImage 2) [maxW, w64 1]) fuel
    (.overflow (fileSite 2)) = true ∧
  agreesB overrideRows 0 (fileImage 2) (stdFrame (fileImage 2)) (mach (fileImage 2) [w64 7, w64 2]) fuel
    (.returned (w64 9)) = true ∧
  agreesB defaultRows 0 (fileImage 1) (stdFrame (fileImage 1)) (mach (fileImage 1) [minW, negOne]) fuel
    (.overflow (fileSite 1)) = true ∧
  -- A consistent relocation of the fourth-parameter spill (store and load) passes.
  validateIR rows 9 (patched pressure_sum_quoted [(24, 0xd8), (128, 0xd8)])
    ((Planner.propose rows 9 (patched pressure_sum_quoted [(24, 0xd8), (128, 0xd8)])).getD ⟨[], []⟩) = true

theorem positive_controls : PositiveControls :=
  ⟨by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel,
   by decide +kernel, by decide +kernel,
   bound_positive (by decide +kernel), bound_positive (by decide +kernel),
   bound_positive (by decide +kernel), bound_positive (by decide +kernel),
   bound_positive (by decide +kernel),
   by decide +kernel, by decide +kernel,
   by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel,
   by decide +kernel,
   by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel,
   by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel,
   by decide +kernel, by decide +kernel,
   bound_positive (by decide +kernel), bound_positive (by decide +kernel),
   by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel,
   by decide +kernel,
   by decide +kernel⟩

/-! ## Arithmetic mutants (add2 body) -/

/-- A1: ADD 49 01 c8 becomes SUB 49 29 c8. -/
def a1 : Image := patched add2_quoted [(24, 0x29)]
/-- A2: JNO becomes an unconditional JMP to the normal continuation plus NOP. -/
def a2 : Image := patched add2_quoted [(26, 0xe9), (27, 0x17), (28, 0), (29, 0), (30, 0), (31, 0x90)]
/-- A3: JNO becomes JNC. -/
def a3 : Image := patched add2_quoted [(27, 0x83)]
/-- A4: JNO becomes JO. -/
def a4 : Image := patched add2_quoted [(27, 0x80)]
/-- A5: TEST R11,R11 inserted between ADD and JNO, trap displacement refreshed. -/
def a5 : Image :=
  let b := bodyOf add2_quoted
  imageWith add2_quoted (patch (b.take 26 ++ [0x4d, 0x85, 0xdb] ++ b.drop 26) [(53, 0x53)])

def ArithmeticMutantControls : Prop :=
  -- A1: 7 + 2 gives 9 in the source and 5 on the mutant.
  (decode a1).isSome = true ∧ (observed a1 (mach a1 [w64 7, w64 2])).regs rax = w64 5 ∧
    refutes 0 a1 (mach a1 [w64 7, w64 2]) ∧ (∀ plan, validateIR rows 0 a1 plan = false) ∧
  -- A2: MAX + 1 must hand off; the mutant returns MIN.
  (decode a2).isSome = true ∧ (observed a2 (mach a2 [maxW, w64 1])).stopped = some .returned ∧
    (observed a2 (mach a2 [maxW, w64 1])).regs rax = minW ∧
    (∀ plan, validateIR rows 0 a2 plan = false) ∧
  -- A3: signed overflow without carry, and carry without signed overflow.
  (decode a3).isSome = true ∧ (observed a3 (mach a3 [maxW, w64 1])).stopped = some .returned ∧
    refutes 0 a3 (mach a3 [maxW, w64 1]) ∧
    (observed a3 (mach a3 [negOne, w64 1])).stopped = some .trapHandoff ∧
    refutes 0 a3 (mach a3 [negOne, w64 1]) ∧ (∀ plan, validateIR rows 0 a3 plan = false) ∧
  -- A4: 1 + 2 wrongly takes the cold arm.
  (decode a4).isSome = true ∧ (observed a4 (mach a4 [w64 1, w64 2])).stopped = some .trapHandoff ∧
    (∀ plan, validateIR rows 0 a4 plan = false) ∧
  -- A5: TEST clears OF, so MAX + 1 wrongly reaches the normal continuation.
  (decode a5).isSome = true ∧ (observed a5 (mach a5 [maxW, w64 1])).stopped = some .returned ∧
    (observed a5 (mach a5 [maxW, w64 1])).regs rax = minW ∧
    (∀ plan, validateIR rows 0 a5 plan = false)

theorem arithmetic_mutant_controls : ArithmeticMutantControls :=
  ⟨by decide +kernel, by decide +kernel, by decide +kernel, refuted (m := mach a1 [w64 7, w64 2]) (by decide +kernel),
   by decide +kernel, by decide +kernel, by decide +kernel, refuted (m := mach a2 [maxW, w64 1]) (by decide +kernel),
   by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel,
     refuted (m := mach a3 [maxW, w64 1]) (by decide +kernel),
   by decide +kernel, by decide +kernel, refuted (m := mach a4 [w64 1, w64 2]) (by decide +kernel),
   by decide +kernel, by decide +kernel, by decide +kernel, refuted (m := mach a5 [maxW, w64 1]) (by decide +kernel)⟩

/-! ## Storage mutants -/

/-- S1: the right-operand copy 4d 89 f1 (mov r9,r14) reads RBX instead. -/
def s1 : Image := patched add2_quoted [(17, 0x49), (19, 0xd9)]
/-- S2: the fourth-parameter store moves from [rbp-8] to [rbp-40]; its load is unchanged. -/
def s2 : Image := patched pressure_sum_quoted [(24, 0xd8)]
/-- S3: the live load of the fourth parameter reads [rbp-40] instead of [rbp-8]. -/
def s3 : Image := patched pressure_sum_quoted [(128, 0xd8)]
/-- S4: map-only mutation of add2's entry cut: local 0 claimed in RDX. -/
def s4Packet : List Byte :=
  editPacket add2_packet fun p =>
    { p with cuts := p.cuts.modifyHead fun c => { c with locations := c.locations.set 0 (some (.reg 2)) } }

def StorageMutantControls : Prop :=
  -- S1: 3 + 1 = 4 in the source; the duplicated left operand gives 6.
  (decode s1).isSome = true ∧ (observed s1 (mach s1 [w64 3, w64 1])).regs rax = w64 6 ∧
    (∀ plan, validateIR rows 0 s1 plan = false) ∧
  -- S2: (1,2,3,4) with the old slot's entry w64 99 returns 131 instead of 36.
  (decode s2).isSome = true ∧
    (observed s2 (mach s2 [w64 1, w64 2, w64 3, w64 4] savedA [(8, w64 99)])).regs rax = w64 131 ∧
    (∀ plan, validateIR rows 9 s2 plan = false) ∧
  -- S3: a distinct valid slot holding 50 yields 82.
  (decode s3).isSome = true ∧
    (observed s3 (mach s3 [w64 1, w64 2, w64 3, w64 4] savedA [(40, w64 50)])).regs rax = w64 82 ∧
    (∀ plan, validateIR rows 9 s3 plan = false) ∧
  -- S4: the bad map refuses while the original map over the same bytes is accepted.
  checkPacket add2_selection add2_quoted s4Packet = .refused .storageMismatch ∧
  checkPacket add2_selection add2_quoted (packetBytes add2_packet) = .accepted

theorem storage_mutant_controls : StorageMutantControls :=
  ⟨by decide +kernel, by decide +kernel, refuted (m := mach s1 [w64 3, w64 1]) (by decide +kernel),
   by decide +kernel, by decide +kernel,
     refuted (m := mach s2 [w64 1, w64 2, w64 3, w64 4] savedA [(8, w64 99)]) (by decide +kernel),
   by decide +kernel, by decide +kernel,
     refuted (m := mach s3 [w64 1, w64 2, w64 3, w64 4] savedA [(40, w64 50)]) (by decide +kernel),
   by decide +kernel, by decide +kernel⟩

/-! ## ABI mutants -/

/-- R1: the R14 reload 4c 8b 75 f0 becomes four NOPs. -/
def r1 : Image := patched add2_quoted [(66, 0x90), (67, 0x90), (68, 0x90), (69, 0x90)]
/-- R2: RBX is reloaded from [rbp-24] instead of [rbp-8]. -/
def r2 : Image := patched add2_quoted [(65, 0xe8)]
/-- R3: POP RBP in the physical epilogue becomes NOP. -/
def r3 : Image := patched add2_quoted [(73, 0x90)]

def AbiMutantControls : Prop :=
  -- R1: RAX is still 9, but the incoming R14 is not restored.
  (decode r1).isSome = true ∧ (observed r1 (mach r1 [w64 7, w64 2])).regs rax = w64 9 ∧
    (observed r1 (mach r1 [w64 7, w64 2])).regs r14 = w64 2 ∧
    (∀ plan, validateIR rows 0 r1 plan = false) ∧
  -- R2: the saved RBX differs from the other slot's word.
  (decode r2).isSome = true ∧
    (observed r2 (mach r2 [w64 7, w64 2] savedA [(24, w64 0x7777)])).regs rbx = w64 0x7777 ∧
    (∀ plan, validateIR rows 0 r2 plan = false) ∧
  -- R3: the exact epilogue is refused at decoding.
  decode r3 = none ∧ (∀ plan, validateIR rows 0 r3 plan = false)

theorem abi_mutant_controls : AbiMutantControls :=
  ⟨by decide +kernel, by decide +kernel, by decide +kernel, refuted (m := mach r1 [w64 7, w64 2]) (by decide +kernel),
   by decide +kernel, by decide +kernel,
     refuted (m := mach r2 [w64 7, w64 2] savedA [(24, w64 0x7777)]) (by decide +kernel),
   by decide +kernel, refuse_of_decode_none (by decide +kernel)⟩

/-! ## Binding mutants -/

/-- T1: the cold JMP is redirected to the normal continuation. -/
def t1 : Image := patched add2_quoted [(50, 0), (51, 0), (52, 0), (53, 0)]
/-- T1': the cold JMP is redirected to another external address. -/
def t1x : Image := patched add2_quoted [(50, 0x66)]
/-- T2: changed line, file or code immediate on the cold arm. -/
def t2line : Image := patched add2_quoted [(34, 0x06)]
def t2file : Image := patched add2_quoted [(40, 0x01)]
def t2code : Image := patched add2_quoted [(45, 0x02)]
/-- T3: the candidate jump and the packet's claimed trap move together. -/
def t3Quoted : QuotedArtifacts := quotedWith add2_quoted [(50, 0x66)]
def t3Packet : List Byte :=
  editPacket add2_packet fun p => { p with span := { p.span with trapAddress := add2_quoted.trapAnchor + 16 } }

def swapCuts (p : Packet) : Packet :=
  match p.cuts with
  | a :: b :: rest => { p with cuts := b :: a :: rest }
  | _ => p

def BindingMutantControls : Prop :=
  -- T1: overflow must reach the independently bound trap.
  (decode t1).isSome = true ∧ (observed t1 (mach t1 [maxW, w64 1])).stopped = some .returned ∧
    (∀ plan, validateIR rows 0 t1 plan = false) ∧
  decode t1x = none ∧ (∀ plan, validateIR rows 0 t1x plan = false) ∧
  -- T2: a generic trap is insufficient; the located handoff must match.
  (observed t2line (mach t2line [maxW, w64 1])).regs r14 = w64 6 ∧
    (∀ plan, validateIR rows 0 t2line plan = false) ∧
  (∀ plan, validateIR rows 0 t2file plan = false) ∧
  (∀ plan, validateIR rows 0 t2code plan = false) ∧
  checkPacket add2_selection (quotedWith add2_quoted [(34, 0x06)]) (packetBytes add2_packet) =
    .refused .guardMismatch ∧
  -- T3: a correlated jump/packet change still fails the independent anchor.
  checkPacket add2_selection t3Quoted t3Packet = .refused .trapAnchorMismatch ∧
  -- Selection: another function's packet, or a mismatched quoted identity.
  checkPacket pressure_sum_selection pressure_sum_quoted (packetBytes pressure_packet) =
    .refused .selectedIdentityMismatch ∧
  checkPacket add2_selection pressure_sum_quoted (packetBytes add2_packet) =
    .refused .selectedIdentityMismatch ∧
  -- Substitution: pick_a's valid capture and packet cannot stand in for the
  -- pressure instance, even relabeled to the pressure ordinal.
  checkPacket pressure_selection pick_a_quoted (packetBytes pick_a_packet) = .refused .selectedIdentityMismatch ∧
  checkPacket { pick_a_selection with functionId := pressure_selection.functionId } pick_a_quoted
    (editPacket pick_a_packet fun p => { p with selection := { p.selection with functionId := pressure_selection.functionId } }) =
    .refused .sourceCensusMismatch ∧
  -- Census: reordered cuts at the same count; changed diagnostic line.
  checkPacket add2_selection add2_quoted (editPacket add2_packet swapCuts) = .refused .sourceCensusMismatch ∧
  checkPacket add2_selection add2_quoted
    (editPacket add2_packet fun p => { p with sites := p.sites.map fun s => { s with line := 6 } }) =
    .refused .sourceCensusMismatch ∧
  -- Span and frame.
  checkPacket add2_selection add2_quoted
    (editPacket add2_packet fun p => { p with span := { p.span with bodyLength := p.span.bodyLength - 1 } }) =
    .refused .imageSpanMismatch ∧
  checkPacket add2_selection add2_quoted (editPacket add2_packet fun p => { p with extent := 112 }) =
    .refused .frameMismatch ∧
  -- Instruction boundary and terminal.
  checkPacket add2_selection (quotedWith add2_quoted [(73, 0x90)]) (packetBytes add2_packet) =
    .refused .invalidInstructionBoundary ∧
  checkPacket add2_selection (quotedWith add2_quoted [(66, 0x90), (67, 0x90), (68, 0x90), (69, 0x90)])
    (packetBytes add2_packet) = .refused .terminalMismatch ∧
  -- Located metadata: the cold arm's file immediate must be the effective file.
  (∀ plan, validateIR overrideRows 0 addImage plan = false) ∧
  (∀ plan, validateIR overrideRows 0 (fileImage 1) plan = false) ∧
  (∀ plan, validateIR defaultRows 0 (fileImage 2) plan = false) ∧
  checkPacket add2_selection (fileQuoted overrideRows 2) (filePacket 0) = .refused .sourceCensusMismatch ∧
  -- Every file index names a row of the quoted source table (52 rows).
  (decodeFunction (locatedRows "fn \"add2\" 2 3 file 51" addRow) 0).isSome = true ∧
  decodeFunction (locatedRows "fn \"add2\" 2 3 file 52" addRow) 0 = none ∧
  decodeFunction (locatedRows addHeader "@52/5:5 binary 4 \"+\" 2 3") 0 = none ∧
  decodeFunction (rows.filter fun r => !isSourceRow r) 0 = none ∧
  checkPacket add2_selection (fileQuoted (locatedRows "fn \"add2\" 2 3 file 52" addRow) 52) (filePacket 52) =
    .refused .unsupportedFragment ∧
  -- Absent, non-canonical or malformed file metadata.
  decodeFunction (locatedRows "fn \"add2\" 2 3 file 0" addRow) 0 = none ∧
  decodeFunction (locatedRows "fn \"add2\" 2 3 file" addRow) 0 = none ∧
  decodeFunction (locatedRows "fn \"add2\" 2 3 file 01" addRow) 0 = none ∧
  decodeFunction (locatedRows "fn \"add2\" 2 3 file 1 file 1" addRow) 0 = none ∧
  decodeFunction (locatedRows "fn \"add2\" 2 3 test" addRow) 0 = none ∧
  decodeFunction (locatedRows addHeader "@02/5:5 binary 4 \"+\" 2 3") 0 = none ∧
  decodeFunction (locatedRows addHeader "@/5:5 binary 4 \"+\" 2 3") 0 = none ∧
  decodeFunction (locatedRows addHeader "@2/5 binary 4 \"+\" 2 3") 0 = none ∧
  decodeFunction (locatedRows addHeader "@2/1/5:5 binary 4 \"+\" 2 3") 0 = none ∧
  decodeFunction (locatedRows addHeader "binary 4 \"+\" 2 3") 0 = none ∧
  -- Malformed packets: trailing payload, missing END, leading zero, double space.
  checkPacket add2_selection add2_quoted (packetBytes (add2_packet ++ " 0")) = .refused .malformedPacket ∧
  checkPacket add2_selection add2_quoted (packetBytes (add2_packet.dropRight 4)) = .refused .malformedPacket ∧
  checkPacket add2_selection add2_quoted (packetBytes ("SEM_BYTE_1 selection 032" ++ add2_packet.drop 23)) =
    .refused .malformedPacket ∧
  checkPacket add2_selection add2_quoted (packetBytes ("SEM_BYTE_1  " ++ add2_packet.drop 11)) =
    .refused .malformedPacket

theorem binding_mutant_controls : BindingMutantControls :=
  ⟨by decide +kernel, by decide +kernel, refuted (m := mach t1 [maxW, w64 1]) (by decide +kernel),
   by decide +kernel, refuse_of_decode_none (by decide +kernel),
   by decide +kernel, refuted (m := mach t2line [maxW, w64 1]) (by decide +kernel),
   refuted (m := mach t2file [maxW, w64 1]) (by decide +kernel),
   refuted (m := mach t2code [maxW, w64 1]) (by decide +kernel),
   by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel,
   by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel,
   by decide +kernel, by decide +kernel,
   refutes_sound (rows := overrideRows) (initial := mach addImage [maxW, w64 1]) (fuel := fuel)
     (frame := stdFrame addImage) (by decide +kernel),
   refutes_sound (rows := overrideRows) (initial := mach (fileImage 1) [maxW, w64 1]) (fuel := fuel)
     (frame := stdFrame (fileImage 1)) (by decide +kernel),
   refutes_sound (rows := defaultRows) (initial := mach (fileImage 2) [maxW, w64 1]) (fuel := fuel)
     (frame := stdFrame (fileImage 2)) (by decide +kernel),
   by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel,
   by decide +kernel,
   by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel,
   by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel,
   by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel⟩

/-! ## Decoder controls -/

def DecoderMutantControls : Prop :=
  -- Positive, unaligned, out-of-frame, narrow and SIB/wrong-base frame accesses.
  decode (patched add2_quoted [(3, 0x08)]) = none ∧
  decode (patched add2_quoted [(3, 0xf9)]) = none ∧
  decode (patched add2_quoted [(3, 0x98)]) = none ∧
  decode (patched add2_quoted [(0, 0x90)]) = none ∧
  decode (patched add2_quoted [(2, 0x1c), (3, 0x24)]) = none ∧
  -- Branch target inside an instruction; truncated immediate.
  decode (patched add2_quoted [(28, 0x17)]) = none ∧
  decode (imageWith add2_quoted ((bodyOf add2_quoted).take 30)) = none ∧
  -- Backwards cycle.
  decode (patched add2_quoted [(58, 0xfb), (59, 0xff), (60, 0xff), (61, 0xff)]) = none ∧
  -- Protected register writes outside the epilogue (R12, RSP).
  decode (patched add2_quoted [(16, 0xdc)]) = none ∧
  decode (patched add2_quoted [(14, 0x48), (16, 0xdc)]) = none ∧
  -- The unmodified body decodes.
  (decode addImage).isSome = true

theorem decoder_mutant_controls : DecoderMutantControls := by
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩ <;> decide +kernel

/-! ## Scope refusals -/

def ScopeRefusalControls : Prop :=
  -- Nearest supported positive.
  checkPacket add2_selection add2_quoted (packetBytes add2_packet) = .accepted ∧
  -- Other arithmetic, wrapping arithmetic, unsigned slots, a seventh parameter.
  checkPacket add2_selection (withRows add2_quoted (replaceRow rows "@5:5 binary 4 \"+\" 2 3" "@5:5 binary 4 \"-\" 2 3"))
    (packetBytes add2_packet) = .refused .unsupportedFragment ∧
  checkPacket add2_selection
    (withRows add2_quoted (replaceRow rows "@5:5 binary 4 \"+\" 2 3" "@5:5 binary 4 \"wrapping_add\" 2 3"))
    (packetBytes add2_packet) = .refused .unsupportedFragment ∧
  checkPacket add2_selection (withRows add2_quoted (replaceRow rows "local \"a\" 3 let" "local \"a\" 7 let"))
    (packetBytes add2_packet) = .refused .unsupportedFragment ∧
  checkPacket add2_selection (withRows add2_quoted (replaceRow rows "fn \"add2\" 2 3" "fn \"add2\" 7 3"))
    (packetBytes add2_packet) = .refused .unsupportedFragment ∧
  -- A call row (add_probe calls add2).
  checkPacket { add2_selection with functionId := 1 } add2_quoted
    (editPacket add2_packet fun p => { p with selection := { p.selection with functionId := 1 } }) =
    .refused .unsupportedFragment ∧
  -- Runtime source-base selection is outside this packet version.
  checkPacket add2_selection add2_quoted
    (match parsePacket (packetBytes add2_packet) with
     | some p => packetBytes (encodePacketTag "1" p)
     | none => []) = .refused .malformedPacket ∧
  -- The SemByte obligation is exactly a universal located-refinement claim.
  (∀ e q b, (semByteObligation e q b).claim = .semByteRefinement ∧
    (semByteObligation e q b).observable = .returnedOrLocatedOverflowWithFrame ∧
    (semByteObligation e q b).projection = .semByteWholeFunctionLocated ∧
    (semByteObligation e q b).quantifiers = semByteQuantifiers e q ∧
    (∀ n, (semByteObligation e q b).quantifiers ≠ .finite n)) ∧
  -- Its universal count is the decoded selected function's parameter count,
  -- the same `f.params` the claim quantifies over; an undecodable selection
  -- names no domain and has no evidence.
  (∀ e q b, ProofEvidence (semByteObligation e q b) →
    ∃ f, decodeFunction q.irRows e.functionId = some f ∧ decodeFunction b.rows b.functionId = some f ∧
      (semByteObligation e q b).quantifiers = .universal f.params (.words 64) true) ∧
  (∀ e q b, decodeFunction q.irRows e.functionId = none →
    (semByteObligation e q b).quantifiers = .unselected ∧ ¬ ProofEvidence (semByteObligation e q b)) ∧
  -- Two and four parameters, and the refused seventh-parameter selection.
  semByteQuantifiers add2_selection add2_quoted = .universal 2 (.words 64) true ∧
  semByteQuantifiers pick_b_selection pick_b_quoted = .universal 2 (.words 64) true ∧
  semByteQuantifiers pressure_selection pressure_quoted = .universal 4 (.words 64) true ∧
  semByteQuantifiers pressure_sum_selection pressure_sum_quoted = .universal 4 (.words 64) true ∧
  semByteQuantifiers add2_selection (withRows add2_quoted (replaceRow rows "fn \"add2\" 2 3" "fn \"add2\" 7 3")) =
    .unselected

theorem scope_refusal_controls : ScopeRefusalControls :=
  ⟨by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel,
   by decide +kernel, by decide +kernel,
   fun _ _ _ => ⟨rfl, rfl, rfl, rfl, fun _ h => by
     simp only [semByteObligation, semByteQuantifiers] at h; split at h <;> exact Vva.Evidence.Quantifiers.noConfusion h⟩,
   fun _ _ _ ev => evidence_arity ev,
   fun _ _ b h => undecoded_no_evidence b h,
   by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel⟩

/-! ## Admission versus equivalence -/

/-- Observational equivalence of returned values over all inputs. -/
def EquivalentReturns (rs : List String) (fa fb : Nat) : Prop :=
  ∃ f g, decodeFunction rs fa = some f ∧ decodeFunction rs fb = some g ∧
    ∀ ρ w, IRExecution f (argumentsFromInputs f ρ) (.returned w) ↔
      IRExecution g (argumentsFromInputs g ρ) (.returned w)

def equivalenceObligation (rs : List String) (fa fb : Nat) : Obligation where
  version := 1
  selection := []
  functionId := fa
  projection := .wholeFunctionPair
  vocabulary := .sourceCheckedI64
  claim := .equivalence
  quantifiers := .universal 2 (.words 64) false
  observable := .returnedValue
  premises := [.admittedSelection]
  artifacts := []
  statement := EquivalentReturns rs fa fb

def pickInputs : Inputs := snapshot (stdFrame pickAImage) (mach pickAImage [w64 0, w64 1])

abbrev pickAdmitted : Prop :=
  ((decodeFunction rows 2).map supportedB) = some true ∧ ((decodeFunction rows 4).map supportedB) = some true

def AdmissionNotEquivalence : Prop :=
  pickAdmitted ∧
  ((decodeFunction rows 2).bind fun f => sourceExit f pickInputs) = some (.returned (w64 0)) ∧
  ((decodeFunction rows 4).bind fun f => sourceExit f pickInputs) = some (.returned (w64 1)) ∧
  ¬ ProofEvidence (equivalenceObligation rows 2 4) ∧
  (∀ a : AdmissionEvidence, ¬ AcceptsRefinement (Evidence.admitted (o := equivalenceObligation rows 2 4) a)) ∧
  -- Original pick_a bytes bound against the changed pick_b IR refuse every plan.
  (∀ plan, validateIR rows 4 pickAImage plan = false)

theorem pick_not_equivalent : ¬ EquivalentReturns rows 2 4 := by
  rintro ⟨f, g, hf, hg, iff⟩
  have ea : sourceExit f pickInputs = some (.returned (w64 0)) := by
    have : ((decodeFunction rows 2).bind fun f => sourceExit f pickInputs) = some (.returned (w64 0)) := by
      decide +kernel
    rw [hf] at this; exact this
  have eb : sourceExit g pickInputs = some (.returned (w64 1)) := by
    have : ((decodeFunction rows 4).bind fun f => sourceExit f pickInputs) = some (.returned (w64 1)) := by
      decide +kernel
    rw [hg] at this; exact this
  have sg : Supported g := by
    have : ((decodeFunction rows 4).map supportedB) = some true := by decide +kernel
    rw [hg] at this; exact Option.some.inj this
  have xa := sourceExit_sound f (argumentsFromInputs f pickInputs) pickInputs (fun _ => rfl) ea
  have xb := sourceExit_sound g (argumentsFromInputs g pickInputs) pickInputs (fun _ => rfl) eb
  have xa' := (iff pickInputs (w64 0)).mp xa
  have := ir_outcome_unique g sg (argumentsFromInputs g pickInputs) _ _ xa' xb
  exact absurd this (by decide)

theorem admission_not_equivalence : AdmissionNotEquivalence :=
  ⟨⟨by decide +kernel, by decide +kernel⟩, by decide +kernel, by decide +kernel,
   fun ev => pick_not_equivalent ev.proof,
   fun a => Vva.Evidence.admission_not_accepted a,
   refuted (m := mach pickAImage [w64 0, w64 1]) (by decide +kernel)⟩

end Vva.SemByte
