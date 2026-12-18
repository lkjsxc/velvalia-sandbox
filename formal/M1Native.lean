import M1Contract

/-! Closed projection of the cc6d82f8 success PE. The fixed instruction
groups below were audited as units, including their branch displacements.
Decode the occupied edge and the ordered retirement stores separately so
that the controls can change behavior while staying in the grammar.
Register meanings and the ABI at leaf entry are assumptions. -/
namespace M1.Native

structure Capture where
  mapHead : String
  occupied : List Nat
  mapTail : String
  unmapHead : String
  retirement : List Nat
  unmapTail : String
  runHead : String
  runTail : String

inductive Op where
  | clear | invalidate | clearOwner | hold | tag | payload
  deriving DecidableEq, Repr

def Op.effect (k : Slot) (f : Frame) : Op → Effect
  | .clear => .pte k none
  | .invalidate => .invalidate k
  | .clearOwner => .owner k none
  | .hold => .mark f .held
  | .tag => .tag 1
  | .payload => .payload f

/-- RAX starts at zero. The held-state address calculation sets it to one.
Only INVLPG may move independently of that register dependency. -/
private def decodeRetirement : List Nat → Option (List Op)
  | [0xc3] => some []
  | 0x49 :: 0x89 :: 0 :: rest => (.clear :: ·) <$> decodeRetirement rest
  | 0x0f :: 1 :: 0x3a :: rest => (.invalidate :: ·) <$> decodeRetirement rest
  | 0x48 :: 0x89 :: 6 :: rest => (.clearOwner :: ·) <$> decodeRetirement rest
  | 0x4d :: 0x8d :: 0x51 :: 0xff :: 0x49 :: 0xc1 :: 0xe2 :: 3 :: 0x4d :: 1 :: 0xe2 ::
    0xb8 :: 1 :: 0 :: 0 :: 0 :: 0x49 :: 0x89 :: 0x82 :: 0x10 :: 0x25 :: 0 :: 0 :: rest =>
      (.hold :: ·) <$> decodeRetirement rest
  | 0x48 :: 0x89 :: 7 :: rest => (.tag :: ·) <$> decodeRetirement rest
  | 0x4c :: 0x89 :: 0x4f :: 8 :: rest => (.payload :: ·) <$> decodeRetirement rest
  | _ => none

structure Paths where
  occupiedTarget : Nat
  retirement : List Op
  deriving DecidableEq, Repr

def decode (b : Capture) : Option Paths := do
  -- 3944: phase 4, child 6, open, identity 1..2, held at 2510 + 8*(id-1).
  -- 39b7: compare both full addresses. R8 is the PTE and RSI its owner.
  guard (b.mapHead == String.join [
    "498b84241801000041bb040000004c39d80f8501010000", "488b0641bb060000004c39d80f85ef000000",
    "4d8b9c2430250000b8010000004939c30f85d9000000", "4d8b084d8d51ffb8010000004939c20f87c4000000",
    "49c1e2034d8d92102500004d01e24d8b1ab8010000004939c30f85a5000000",
    "b8000000404839c20f8423000000b8001000404839c20f857c000000",
    "4d8d842408c00000498db42428250000e9100000004d8d842400c00000498db42420250000",
    "488b064885c0"])
  let [0x0f, 0x85, displacement, 0, 0, 0] := b.occupied | none
  let target := 0x39fe + 6 + displacement
  guard (target == 0x3a4f || target == 0x3a04)
  -- 3a04: compare RCX with R9. Image is pool+5, data is pool+4096+7 with NX.
  -- 3a38: PTE, owner, mapped, Ok. 3a4f: Err and R9. 3a5c: trap (1,22).
  guard (b.mapTail == String.join [
    "4c39c90f8542000000", "498d842405e0010041bb010000004d39d90f8414000000",
    "488d800210000049bb00000000000000804c09d8", "4989004c890eb802000000498902b800000000488907c3",
    "b8010000004889074c894f08c3", "b80000000041bf0100000041be16000000e91fd6ffff"])
  -- 3a72: same child and address guards. 3af2: empty, image or data.
  -- 3b0c: save RDI, zero 512 qwords through RDX, restore RDI. 3b22: EAX=0.
  guard (b.unmapHead == String.join [
    "498b84241801000041bb040000004c39d80f85cf000000", "488b0641bb060000004c39d80f85bd000000",
    "4d8b9c2430250000b8010000004939c30f85a7000000",
    "b8000000404839c20f8423000000b8001000404839c20f8582000000",
    "4d8d842408c00000498db42428250000e9100000004d8d842400c00000498db42420250000",
    "4c8b0e4d85c90f8451000000b8020000004939c10f8516000000",
    "4989fb4889d7b900020000b800000000f348ab4c89dfb800000000"])
  guard (b.retirement.length == 0x3b4f - 0x3b27)
  let ops ← decodeRetirement b.retirement
  guard (ops.filter (· != .invalidate) == [.clear, .clearOwner, .hold, .tag, .payload])
  -- 3b4f: None and trap (1,26).
  guard (b.unmapTail == "b800000000488907c3b80000000041bf0100000041be1a000000e923d5ffff")
  -- 3b6e: CPU 7 and child 6. Zero event payload. Test both owners before RCX.
  guard (b.runHead == String.join [
    "498b84241801000041bb040000004c39d80f85d2010000", "488b0641bb070000004c39d80f85c0010000",
    "4d8b9c2430250000b8010000004939c30f85aa010000", "488b0241bb060000004c39d80f8598010000",
    "b800000000488947084889471048894718", "4d8b9c2420250000b8010000004939c30f8568010000",
    "4d8b9c2428250000b8020000004939c30f8552010000", "4885c90f8440010000"])
  -- 3d43: IRETQ, Deadline, Unmapped and trap (1,30). The positive
  -- stack check, entry setup and event veneer are outside the projection.
  guard (b.runTail == "48cfb803000000488907c3b804000000488907c3b80000000041bf0100000041be1e000000e924d3ffff")
  return ⟨target, ops⟩

/-- Replace the three selected calls by their native paths. All other
calls keep the post-Machine.memory API semantics. -/
def project (d : Paths) (s : State) (c : Call) : Option Trace := do
  match c with
  | .map f dest right =>
    guard (s.phase == .live && s.lease f == .held)
    let err := [Effect.tag 1, .payload f]
    let some k := dest | return err
    if (s.owners.get k).isSome && d.occupiedTarget == 0x3a4f then return err
    if !right then return err
    return [.pte k (some f), .owner k (some f), .mark f .mapped, .tag 0]
  | .unmap dest =>
    guard (s.phase == .live)
    let some k := dest | return [.tag 0]
    let some f := s.owners.get k | return [.tag 0]
    let tail := d.retirement.map (Op.effect k f)
    if f.id == 2 then return .scrub k :: tail
    return tail
  | .run zero =>
    guard (s.phase == .live)
    if s.owners.code.map Frame.id != some 1 then return [.tag 4]
    if s.owners.stack.map Frame.id != some 2 then return [.tag 4]
    if zero then return [.tag 3]
    return [.enter]
  | _ => plan s c

def agrees (d : Paths) : Bool :=
  states.all fun s => calls.all fun c => project d s c == plan s c

theorem trace_agreement (d : Paths) (ok : agrees d) (s : State) (h : s.valid) (c : Call) :
    project d s c = plan s c :=
  eq_of_beq (List.all_eq_true.mp (List.all_eq_true.mp ok s (mem_states s h)) c (mem_calls c))

theorem projected_conservation (d : Paths) (ok : agrees d) {s : State} {c : Call} {t : Trace}
    (h : s.valid) (ht : project d s c = some t) :
    (commit s t).valid ∧ ∀ f, balance s c t f = true :=
  conservation h ((trace_agreement d ok s h c).symm.trans ht)

end M1.Native
