import Input

open Vva

/-! File I/O and image location are outside the proof. Copy exact substrings
    and bytes into a fresh Lean input; the kernel reparses both projections. -/
namespace Project

private def ensure (b : Bool) (reason : String) : Except String Unit :=
  if b then .ok () else .error reason

private def entryText (ir : String) : Except String String := do
  let lines := ir.splitOn "\n"
  ensure (lines.head? == some "velvalia-ir 1") "expected canonical IR version 1"
  let prefixTypes := ["type \"()\" unit", "type \"bool\" bool", "type \"i32\" int 32 signed",
                      "type \"i64\" int 64 signed", "type \"usize\" int 64 unsigned",
                      "type \"u8\" int 8 unsigned", "type \"f64\" f64"]
  ensure ((lines.filter (·.startsWith "type ")).take 7 == prefixTypes) "unexpected primitive type indices"
  let isProbe := fun (s : String) => s.startsWith "fn \"probe\" "
  ensure ((lines.filter isProbe).length == 1) "expected exactly one probe"
  let suffix := lines.dropWhile (!isProbe ·)
  let (body, rest) := suffix.span (· != "endfn")
  ensure (!rest.isEmpty) "unterminated probe"
  return "\n".intercalate (body ++ ["endfn"])

private def number (image : ByteArray) (offset size : Nat) : Except String Nat := do
  ensure (offset + size ≤ image.size) "truncated ELF field"
  let mut v := 0
  for i in [:size] do
    v := v + image[offset+i]!.toNat * 256^i
  return v

private def bytesAt (image : ByteArray) (atFile : Nat) (pattern : List Nat) : Bool :=
  (image.extract atFile (atFile + pattern.length)).data.toList.map UInt8.toNat == pattern

structure Region where
  start : Nat
  stop : Nat

/-- Follow the no-grant dispatch from the ELF entry inside its executable
    PT_LOAD, then the stack guard's direct success edge. Refuse other layouts. -/
private def locate (image : ByteArray) : Except String Region := do
  ensure (bytesAt image 0 [0x7f, 0x45, 0x4c, 0x46, 2, 1, 1]) "expected ELF64 little endian"
  ensure ((← number image 16 2) == 2 && (← number image 18 2) == 62) "expected x86-64 ET_EXEC"
  let entry ← number image 24 8
  let ph ← number image 32 8
  let size ← number image 54 2
  let count ← number image 56 2
  ensure (size == 56 && ph + count * size ≤ image.size) "invalid program header table"
  let mut found : Option (Nat × Nat) := none
  for i in [:count] do
    let h := ph + i * size
    if (← number image h 4) == 1 && (← number image (h+4) 4) == 5 then
      let offset ← number image (h+8) 8
      let va ← number image (h+16) 8
      let len ← number image (h+32) 8
      ensure (offset + len ≤ image.size) "truncated executable segment"
      if va ≤ entry && entry < va + len then
        ensure found.isNone "ambiguous entry mapping"
        found := some (offset + (entry - va), offset + len)
  let some (start, limit) := found | throw "entry outside an RX segment"
  -- Current no-grant startup: restore stack, clear EBP, call the selected entry,
  -- save RAX in the runtime result slot. Anchor to e_entry, never search for values.
  let site := start + 0x168
  ensure (bytesAt image site [0x49,0x8b,0x64,0x24,0x30,0xbd,0,0,0,0,0xe8] &&
          bytesAt image (site+15) [0x49,0x89,0x44,0x24,0x18]) "unrecognized entry dispatch"
  let rel ← number image (site+11) 4
  ensure (rel < 2^31) "unsupported backward entry call"
  let callee := site + 15 + rel
  ensure (bytesAt image callee [0x49,0x89,0xe3,0xb8] &&
          bytesAt image (callee+8) [0x49,0x29,0xc3,0x0f,0x82,0x1e,0,0,0,0x4d,0x39,0xeb,0x0f,0x83])
          "unrecognized stack guard"
  let guardJump ← number image (callee+22) 4
  ensure (guardJump == 43) "unexpected stack guard success edge"
  let frame := callee + 26 + guardJump
  ensure (bytesAt image frame [0x55,0x48,0x89,0xe5,0xb8] &&
          bytesAt image (frame+9) [0x48,0x29,0xc4]) "unrecognized frame setup"
  let first := frame + 12
  let terminator := X86.exitBytes.map Fin.val
  -- The theorem decodes the whole extracted slice to its exact terminator.
  -- A delimiter occurring inside an immediate can cause conservative refusal.
  for pos in [first:limit] do
    if image[pos]! == 0xe9 && bytesAt image pos terminator && pos + terminator.length ≤ limit then
      return ⟨first, pos + terminator.length⟩
  throw "missing supported epilogue inside the executable segment"

private def unwrap {α : Type} (v : Except String α) : IO α :=
  match v with
  | .ok a => pure a
  | .error e => throw (IO.userError e)

private def witnessHeader :=
  "import Input\nopen Vva Vva.Input\nset_option maxRecDepth 8192\nset_option maxHeartbeats 4000000\n"

private def emit (ir elf out : String) : IO Unit := do
  let entry ← unwrap (entryText (← IO.FS.readFile ir))
  let image ← IO.FS.readBinFile elf
  let region ← unwrap (locate image)
  let bytes := (image.extract region.start region.stop).data.toList.map UInt8.toNat
  let literal := "[" ++ ",".intercalate (bytes.map toString) ++ "]"
  IO.FS.writeFile out (witnessHeader ++
    "def entryText : String := " ++ reprStr entry ++ "\n" ++
    "def regionBytes : List X86.Byte := " ++ literal ++ "\n" ++
    "theorem acceptedPair : validatesText entryText regionBytes = true := by decide\n" ++
    "def checkedReturn := checked_text_refines entryText regionBytes acceptedPair\n" ++
    "#print axioms checkedReturn\n")
  IO.println s!"ELF file [{region.start}, {region.stop}), {bytes.length} bytes"

private def mutate (elf out : String) : IO Unit := do
  let image ← IO.FS.readBinFile elf
  let region ← unwrap (locate image)
  let sites := (List.range (region.stop-region.start)).map (· + region.start)
  let [site] := sites.filter (fun p => bytesAt image p [0x49,0x31,0xc8])
    | throw (IO.userError "expected one xor r8,rcx in the selected region")
  IO.FS.writeBinFile out (image.set! (site+1) 0x21)
  IO.println s!"ELF file offset {site+1}: XOR -> AND"

def run (args : List String) : IO Unit := do
  match args with
  | ["pair", ir, elf, out] => emit ir elf out
  | ["mutate", elf, out] => mutate elf out
  | ["entry", ir, out] => do
    let entry ← unwrap (entryText (← IO.FS.readFile ir))
    IO.FS.writeFile out (witnessHeader ++ "def entryText : String := " ++ reprStr entry ++ "\n")
  | _ => throw (IO.userError "expected pair IR ELF OUTPUT, mutate ELF OUTPUT, or entry IR OUTPUT")

end Project

def main := Project.run
