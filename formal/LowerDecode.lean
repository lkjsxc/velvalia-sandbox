import LowerMachine
/-! Decode every supplied byte, including unreachable instructions.
Only register instructions and the exact RAX-preserving epilogue are admitted.
File selection, frame validity, ISA correspondence and the external trap ABI
remain explicit boundaries. Neither disassembler text nor emitter metadata
is used as instruction authority. -/
namespace Vva.LowerDecode
open LowerMachine
abbrev Byte := Fin 256
def le : List Byte → Nat
  | [] => 0
  | b::bs => b.val + 256 * le bs
def register (n : Nat) : Reg := ⟨n % 16, Nat.mod_lt n (by decide)⟩
def relative (next raw : Nat) : Option Nat := do
  let delta : Int := if raw < 2^31 then raw else (raw : Int) - 2^32
  let target := (next : Int) + delta
  guard (0 ≤ target ∧ target < 2^64)
  return target.toNat

structure Prefix where
  rex : Nat
  count : Nat
  opcode : Nat
  rest : List Byte

def parsePrefix (bs : List Byte) : Option Prefix := do
  let b::tail := bs | none
  if 0x40 ≤ b.val && b.val ≤ 0x4f then
    let op::rest := tail | none
    return ⟨b.val,2,op.val,rest⟩
  return ⟨0,1,b.val,tail⟩

def rmReg (rex m : Nat) : Reg := register (m % 8 + 8 * (rex % 2))
def fieldReg (rex m : Nat) : Reg := register (m / 8 % 8 + 8 * (rex / 4 % 2))
def wide (rex : Nat) : Bool := rex / 8 % 2 == 1
def noX (rex : Nat) : Bool := rex / 2 % 2 == 0

def movzx (bs : List Byte) : Option (Reg × Reg × Nat × List Byte) := do
  let p ← parsePrefix bs
  guard (p.opcode == 0x0f && !wide p.rex && noX p.rex)
  let op::m::tail := p.rest | none
  guard (op.val == 0xb6 && m.val ≥ 192)
  guard (p.rex != 0 || m.val % 8 < 4)
  return (fieldReg p.rex m.val,rmReg p.rex m.val,p.count+2,tail)

def one (pc : Nat) (bs : List Byte) : Option (Node × List Byte) := do
  if bs == [0x48,0x89,0xec,0x5d,0xc3] then
    return (⟨pc,pc+5,.ret⟩,[])
  let p ← parsePrefix bs
  if p.opcode == 0x90 && p.rex == 0 then
    return (⟨pc,pc+1,.nop⟩,p.rest)
  if p.opcode == 0xe9 && p.rex == 0 then
    guard (p.rest.length ≥ 4)
    let q ← relative (pc+5) (le (p.rest.take 4))
    return (⟨pc,pc+5,.jump q⟩,p.rest.drop 4)
  if 0xb8 ≤ p.opcode && p.opcode ≤ 0xbf then
    guard ([0,0x41,0x48,0x49].contains p.rex)
    let count := if wide p.rex then 8 else 4
    guard (p.rest.length ≥ count)
    return (⟨pc,pc+p.count+count,.imm
      (register (p.opcode-0xb8+8*(p.rex%2))) (BitVec.ofNat 64 (le (p.rest.take count)))⟩,
      p.rest.drop count)
  if p.opcode == 0x0f then
    let op::rest := p.rest | none
    if 0x80 ≤ op.val && op.val ≤ 0x8f then
      guard (p.rex == 0 && rest.length ≥ 4)
      let q ← relative (pc+6) (le (rest.take 4))
      return (⟨pc,pc+6,.branch (op.val-0x80) q⟩,rest.drop 4)
    let m::tail := rest | none
    guard (m.val ≥ 192 && noX p.rex)
    if op.val == 0xaf then
      guard (wide p.rex)
      return (⟨pc,pc+p.count+2,.imul (fieldReg p.rex m.val) (rmReg p.rex m.val)⟩,tail)
    if op.val == 0xb6 then
      let (d,a,size,remaining) ← movzx bs
      return (⟨pc,pc+size,.movzx d a⟩,remaining)
    if 0x90 ≤ op.val && op.val ≤ 0x9f then
      guard (!wide p.rex && p.rex / 4 % 2 == 0 && m.val / 8 % 8 == 0)
      guard (p.rex != 0 || m.val % 8 < 4)
      let d := rmReg p.rex m.val
      let (d',a,size,remaining) ← movzx tail
      guard (d == d' && a == d)
      return (⟨pc,pc+p.count+2+size,.setcc d (op.val-0x90)⟩,remaining)
    none
  else
    let m::tail := p.rest | none
    guard (m.val ≥ 192 && wide p.rex && noX p.rex)
    let d := rmReg p.rex m.val
    let a := fieldReg p.rex m.val
    let op ← match p.opcode with
      | 0x89 => some (.mov d a)
      | 0x01 => some (.add d a)
      | 0x29 => some (.sub d a)
      | 0x39 => some (.cmp d a)
      | 0x85 => some (.test d a)
      | 0x31 => some (.xor d a)
      | 0xf7 => if m.val / 8 % 8 == 4 && p.rex / 4 % 2 == 0
          then some (.mul d) else none
      | _ => none
    return (⟨pc,pc+p.count+1,op⟩,tail)

def decodeWith : Nat → Nat → List Byte → Option Code
  | 0,_,_ => none
  | fuel+1,pc,bs => do
    let (n,tail) ← one pc bs
    if tail.isEmpty then
      guard (n.op == .ret)
      return [n]
    guard (n.next > pc && n.op != .ret)
    return n :: (← decodeWith fuel n.next tail)

def targets (code : Code) (trap : Nat) : Bool :=
  let addresses := code.map Node.address
  let valid := fun q => addresses.contains q || q == trap
  code.all fun n => preservesABI n.op &&
    match n.op with
    | .jump q => valid q
    | .branch cc q => cc < 16 && cc != 10 && cc != 11 && valid q && addresses.contains n.next
    | .ret => true
    | _ => addresses.contains n.next

def decode (bytes : List Byte) (entry trap : Nat) : Option Code := do
  guard (entry < 2^64 ∧ entry+bytes.length < 2^64 ∧ trap < 2^64)
  guard (trap < entry || entry+bytes.length ≤ trap)
  let code ← decodeWith (bytes.length+1) entry bytes
  guard (targets code trap)
  return code ++ [⟨trap,trap,.trap⟩]

/-- A successful decoder checks exact byte coverage and jump boundaries.
Its interpretation as physical x86 is part of the stated ISA boundary. -/
theorem decoded_targets {bytes entry trap code}
    (h : decode bytes entry trap = some code) :
    ∃ body, decodeWith (bytes.length+1) entry bytes = some body ∧
      targets body trap = true ∧ code = body ++ [⟨trap,trap,.trap⟩] := by
  unfold decode at h
  by_cases e : entry < 2^64 ∧ entry+bytes.length < 2^64 ∧ trap < 2^64
  · by_cases t : trap < entry ∨ entry+bytes.length ≤ trap
    · cases hd : decodeWith (bytes.length+1) entry bytes with
      | none => simp [guard,e,t,hd] at h
      | some body =>
        by_cases valid : targets body trap = true
        · simp [guard,e,t,hd,valid] at h
          exact ⟨body,rfl,valid,h.symm⟩
        · simp [guard,e,t,hd,valid] at h
          change (none : Option Code) = some code at h
          contradiction
    · simp [guard,e,t] at h
      change (none : Option Code) = some code at h
      contradiction
  · simp [guard,e] at h
    change (none : Option Code) = some code at h
    contradiction
theorem decoded_abi {bytes entry trap code}
    (h : decode bytes entry trap = some code) :
    code.all (fun n => preservesABI n.op) = true := by
  obtain ⟨body,_decoded,valid,rfl⟩ := decoded_targets h
  have allowed : body.all (fun n => preservesABI n.op) = true := by
    apply List.all_eq_true.mpr
    intro n mem
    have each := List.all_eq_true.mp valid n mem
    simp only [Bool.and_eq_true] at each
    exact each.1
  simp only [List.all_append,allowed]
  rfl

theorem decoded_frame_preserved {bytes entry trap code s post r}
    (h : decode bytes entry trap = some code)
    (reserved : protectedReg r = true)
    (path : Trace (LowerMachine.step code) s post) :
    post.cells (.reg r) = s.cells (.reg r) :=
  trace_preservesABI (decoded_abi h) reserved path

#print axioms decoded_abi
#print axioms decoded_frame_preserved
#print axioms decoded_targets
end Vva.LowerDecode
