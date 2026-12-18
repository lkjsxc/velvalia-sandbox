import Scalar

namespace Vva.X86

/-- Only caller-saved registers used by the scalar region. RSP, RBP, ambient
    platform registers, stores, flags consumers and control transfers are excluded. -/
inductive Reg where
  | ax | cx | r8 | r9
  deriving DecidableEq, Repr

inductive Op where
  | imm (dst : Reg) (value : Word)
  | mov (dst src : Reg)
  | xor (dst src : Reg)
  | and (dst src : Reg)
  | or (dst src : Reg)
  deriving Repr

abbrev Regs (α : Type) := Reg → α

def write (r : Regs α) (dst : Reg) (v : α) : Regs α :=
  fun i => if i = dst then v else r i

/-- Architectural data results for the register region. No later instruction
    reads RFLAGS. The enclosing calling convention observes RAX at return. -/
def machine (r : Regs Word) : Op → Regs Word
  | .imm d w => write r d w
  | .mov d s => write r d (r s)
  | .xor d s => write r d (r d ^^^ r s)
  | .and d s => write r d (r d &&& r s)
  | .or d s => write r d (r d ||| r s)

private def known2 (f : Word → Word → Word) (x y : Option Word) : Option Word := do
  return f (← x) (← y)

def track (r : Regs (Option Word)) : Op → Regs (Option Word)
  | .imm d w => write r d (some w)
  | .mov d s => write r d (r s)
  | .xor d s => write r d (known2 (· ^^^ ·) (r d) (r s))
  | .and d s => write r d (known2 (· &&& ·) (r d) (r s))
  | .or d s => write r d (known2 (· ||| ·) (r d) (r s))

private def Agrees (k : Regs (Option Word)) (r : Regs Word) : Prop :=
  ∀ i w, k i = some w → r i = w

private theorem agrees_write (h : Agrees k r) (d : Reg)
    (v : Option Word) (w : Word) (hv : ∀ x, v = some x → w = x) :
    Agrees (write k d v) (write r d w) := by
  intro i a ha
  by_cases eq : i = d
  · subst i; simpa [write] using hv a (by simpa [write] using ha)
  · exact (by simpa [write, eq] using h i a (by simpa [write, eq] using ha))

private theorem known2_sound (h : Agrees k r) (d s : Reg) (f : Word → Word → Word) :
    ∀ x, known2 f (k d) (k s) = some x → f (r d) (r s) = x := by
  intro x hx
  cases hd : k d <;> cases hs : k s <;> simp [known2, hd, hs] at hx
  rw [h _ _ hd, h _ _ hs, hx]

private theorem track_sound (h : Agrees k r) (op : Op) :
    Agrees (track k op) (machine r op) := by
  cases op with
  | imm d w => exact agrees_write h _ _ _ (by simp)
  | mov d s => exact agrees_write h _ _ _ (h s)
  | xor d s | and d s | or d s => exact agrees_write h _ _ _ (known2_sound h _ _ _)

private theorem trace_sound (ops : List Op) (h : Agrees k r) :
    Agrees (ops.foldl track k) (ops.foldl machine r) := by
  induction ops generalizing k r with
  | nil => exact h
  | cons i is ih => exact ih (track_sound h i)

abbrev Byte := Fin 256

def littleEndian : List Byte → Nat
  | [] => 0
  | b :: bs => b.val + 256 * littleEndian bs

private def reg : Nat → Option Reg
  | 0 => some .ax
  | 1 => some .cx
  | 8 => some .r8
  | 9 => some .r9
  | _ => none

private def regOp (rex opcode modrm : Byte) : Option Op := do
  guard ([0x48, 0x49, 0x4c, 0x4d].contains rex.val && modrm.val ≥ 192)
  let dst ← reg (modrm.val % 8 + 8 * (rex.val % 2))
  let src ← reg (modrm.val / 8 % 8 + 8 * (rex.val / 4 % 2))
  match opcode.val with
  | 0x89 => return .mov dst src
  | 0x31 => return .xor dst src
  | 0x21 => return .and dst src
  | 0x09 => return .or dst src
  | _ => none

/-- The slice includes its exact exit signature: jmp next; mov rsp,rbp;
    pop rbp; ret. The machine theorem concerns RAX at entry to that epilogue. -/
def exitBytes : List Byte := [0xe9, 0, 0, 0, 0, 0x48, 0x89, 0xec, 0x5d, 0xc3]

private def decodeWith : Nat → List Byte → Option (List Op)
  | 0, _ => none
  | fuel + 1, bytes => do
    if bytes = exitBytes then return []
    let rex :: opcode :: rest := bytes | none
    if (rex.val = 0x41 || rex.val = 0x49) && (opcode.val = 0xb8 || opcode.val = 0xb9) then
      let count := if rex.val = 0x41 then 4 else 8
      guard (rest.length ≥ count)
      let dst := if opcode.val = 0xb8 then Reg.r8 else Reg.r9
      let w := BitVec.ofNat 64 (littleEndian (rest.take count))
      return .imm dst w :: (← decodeWith fuel (rest.drop count))
    let modrm :: tail := rest | none
    let ins ← regOp rex opcode modrm
    return ins :: (← decodeWith fuel tail)

def decode (bytes : List Byte) : Option (List Op) := decodeWith (bytes.length + 1) bytes

def predict (ops : List Op) : Option Word := ops.foldl track (fun _ => none) .ax

/-- Individual translation validation. Decode the supplied bytes independently
    of producer allocation and compare the returned register to the IR result. -/
def validate (p : Body n) (bytes : List Byte) : Bool :=
  match decode bytes, denote p with
  | some ops, some w => admit p && predict ops == some w
  | _, _ => false

theorem return_refinement (p : Body n) (bytes : List Byte) (h : validate p bytes = true) :
    ∃ ops w, decode bytes = some ops ∧ admit p = true ∧ denote p = some w ∧
      ∀ incoming : Regs Word, ops.foldl machine incoming .ax = w := by
  unfold validate at h
  cases hd : decode bytes with
  | none => simp [hd] at h
  | some ops =>
    cases hw : denote p with
    | none => simp [hd, hw] at h
    | some w =>
      simp [hd, hw] at h
      refine ⟨ops, w, rfl, h.1, rfl, ?_⟩
      intro incoming
      apply trace_sound ops (k := fun _ => none) (r := incoming) (by simp [Agrees]) .ax w
      exact h.2

end Vva.X86
