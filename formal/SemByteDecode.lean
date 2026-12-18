import SemByteMachine

/-! Exact decoding of the complete selected body region. Every byte belongs
to exactly one decoded node; cold arms and unreachable bytes are decoded too.
Supported forms: full-width register moves, aligned negative-displacement
RBP frame stores/loads (disp8/disp32, no SIB, no index), the three legitimate
immediate forms (zero-extended imm32, sign-extended REX.W C7 /0 imm32, imm64),
register ADD/SUB/TEST, JO/JNO/JC/JNC rel32, JMP rel32/rel8, NOP and the exact
`mov rsp,rbp; pop rbp; ret` epilogue. Everything else refuses. -/
namespace Vva.SemByte

def u32 (b0 b1 b2 b3 : Byte) : Nat :=
  b0.toNat + 256 * (b1.toNat + 256 * (b2.toNat + 256 * b3.toNat))

def s32 (b0 b1 b2 b3 : Byte) : Int :=
  let n := u32 b0 b1 b2 b3
  if n < 2^31 then n else (n : Int) - 2^32

def s8 (b : Byte) : Int := if b.toNat < 128 then b.toNat else (b.toNat : Int) - 256

def u64 (bs : List Byte) : Nat := bs.foldr (fun b acc => b.toNat + 256 * acc) 0

def regOf (n : Nat) : Reg := ⟨n % 16, Nat.mod_lt _ (by decide)⟩

/-- Relative target from the actual next-byte address. -/
def relTarget (next : Nat) (rel : Int) : Option Nat :=
  let t := (next : Int) + rel
  if 0 ≤ t then some t.toNat else none

/-- A negative RBP displacement naming a valid aligned in-frame cell. -/
def frameDistance (frameBytes : Nat) (disp : Int) : Option Nat :=
  if disp < 0 ∧ SlotOK frameBytes (-disp).toNat then some (-disp).toNat else none

/-- REX.W ModRM forms with RBP-relative memory or a register operand. -/
def modrmForm (frameBytes : Nat) (rex : Nat) (opcode : Nat) (rest : List Byte) :
    Option (Op × Nat) := do
  let m :: tail := rest | none
  let mm := m.toNat / 64
  let reg := regOf (m.toNat / 8 % 8 + 8 * (rex / 4 % 2))
  let rm := regOf (m.toNat % 8 + 8 * (rex % 2))
  guard (rex / 8 % 2 = 1 ∧ rex / 2 % 2 = 0)
  if mm = 3 then
    match opcode with
    | 0x89 => some (.movRR rm reg, 3)
    | 0x8b => some (.movRR reg rm, 3)
    | 0x01 => some (.add rm reg, 3)
    | 0x29 => some (.sub rm reg, 3)
    | 0x85 => some (.test rm reg, 3)
    | _ => none
  else
    -- Only [rbp + disp]: rm field 5 without REX.B; SIB/RIP/other bases refuse.
    guard (m.toNat % 8 = 5 ∧ rex % 2 = 0 ∧ (mm = 1 ∨ mm = 2))
    let (disp, len) ← if mm = 1 then
        match tail with
        | d :: _ => some (s8 d, 4)
        | _ => none
      else
        match tail with
        | d0 :: d1 :: d2 :: d3 :: _ => some (s32 d0 d1 d2 d3, 7)
        | _ => none
    let d ← frameDistance frameBytes disp
    match opcode with
    | 0x89 => some (.store d reg, len)
    | 0x8b => some (.load reg d, len)
    | _ => none

/-- Decode one instruction at `addr`; returns the operation and its length. -/
def decodeOne (frameBytes addr : Nat) (bs : List Byte) : Option (Op × Nat) :=
  match bs with
  | b0 :: rest =>
    let x := b0.toNat
    if x = 0x48 ∧ rest.take 2 = [0x89, 0xec] then some (.movRspRbp, 3)
    else if x = 0x5d then some (.popRbp, 1)
    else if x = 0xc3 then some (.ret, 1)
    else if x = 0x90 then some (.nop, 1)
    else if 0xb8 ≤ x ∧ x < 0xc0 then
      match rest with
      | i0 :: i1 :: i2 :: i3 :: _ => some (.movImm (regOf (x - 0xb8)) (BitVec.ofNat 64 (u32 i0 i1 i2 i3)), 5)
      | _ => none
    else if x = 0xe9 then
      match rest with
      | i0 :: i1 :: i2 :: i3 :: _ => (relTarget (addr + 5) (s32 i0 i1 i2 i3)).map (fun t => (.jmp t, 5))
      | _ => none
    else if x = 0xeb then
      match rest with
      | i0 :: _ => (relTarget (addr + 2) (s8 i0)).map (fun t => (.jmp t, 2))
      | _ => none
    else if x = 0x0f then
      match rest with
      | c :: i0 :: i1 :: i2 :: i3 :: _ =>
        let cc : Option Cond := match c.toNat with
          | 0x80 => some .o | 0x81 => some .no | 0x82 => some .c | 0x83 => some .nc | _ => none
        match cc with
        | some cc => (relTarget (addr + 6) (s32 i0 i1 i2 i3)).map (fun t => (.jcc cc t, 6))
        | none => none
      | _ => none
    else if 0x40 ≤ x ∧ x < 0x50 then
      let rex := x - 0x40
      match rest with
      | o :: tail =>
        let y := o.toNat
        if 0xb8 ≤ y ∧ y < 0xc0 then
          let r := regOf (y - 0xb8 + 8 * (rex % 2))
          if rex / 8 % 2 = 1 then
            -- REX.W B8+r imm64
            if rex / 2 % 4 = 0 ∧ 8 ≤ tail.length then
              some (.movImm r (BitVec.ofNat 64 (u64 (tail.take 8))), 10)
            else none
          else if rex / 2 % 4 = 0 then
            match tail with
            | i0 :: i1 :: i2 :: i3 :: _ =>
              some (.movImm r (BitVec.ofNat 64 (u32 i0 i1 i2 i3)), 6)
            | _ => none
          else none
        else if y = 0xc7 then
          -- REX.W C7 /0 imm32, sign-extended
          match tail with
          | m :: i0 :: i1 :: i2 :: i3 :: _ =>
            if rex / 8 % 2 = 1 ∧ rex / 2 % 4 = 0 ∧ m.toNat / 64 = 3 ∧ m.toNat / 8 % 8 = 0 then
              some (.movImm (regOf (m.toNat % 8 + 8 * (rex % 2)))
                (BitVec.ofInt 64 (s32 i0 i1 i2 i3)), 7)
            else none
          | _ => none
        else modrmForm frameBytes rex y tail
      | [] => none
    else none
  | [] => none

def decodeFrom (frameBytes : Nat) : Nat → Nat → List Byte → Option Code
  | _, _, [] => some []
  | 0, _, _ :: _ => none
  | fuel + 1, addr, b :: bs => do
    let (op, len) ← decodeOne frameBytes addr (b :: bs)
    if 0 < len ∧ len ≤ (b :: bs).length then
      let rest ← decodeFrom frameBytes fuel (addr + len) ((b :: bs).drop len)
      some (⟨addr, addr + len, op, (b :: bs).take len⟩ :: rest)
    else none

/-! ## Structural well-formedness -/

def target? : Op → Option Nat
  | .jcc _ t | .jmp t => some t
  | _ => none

def writes : Op → List Reg
  | .movRR d _ | .movImm d _ | .load d _ | .add d _ | .sub d _ => [d]
  | .movRspRbp => [rsp]
  | .popRbp => [rbp, rsp]
  | .ret => [rsp]
  | _ => []

def isEpilogueOp : Op → Bool
  | .movRspRbp | .popRbp | .ret => true
  | _ => false

def bodyEnd (image : Image) : Nat := image.base + image.bytes.length
def epilogueAddr (image : Image) : Nat := image.base + image.epilogue

/-- Interior epilogue addresses (POP and RET) are reached only by fallthrough. -/
def interior (image : Image) (t : Nat) : Bool :=
  t == epilogueAddr image + 3 || t == epilogueAddr image + 4

def isAddr (code : Code) (t : Nat) : Bool := code.any (fun n => n.addr == t)

def nodeOK (image : Image) (code : Code) (n : Node) : Bool :=
  decide (n.addr < n.next) &&
  (if isEpilogueOp n.op then decide (epilogueAddr image ≤ n.addr)
   else (writes n.op).all (fun r => !protectedReg r) && decide (n.addr < epilogueAddr image)) &&
  match target? n.op with
  | none => true
  | some t =>
    match n.op with
    | .jmp _ =>
      (t == image.trap) ||
        (decide (n.addr < t) && isAddr code t && !interior image t && t != image.trap)
    | _ => decide (n.addr < t) && isAddr code t && !interior image t && t != image.trap

def contiguous : Nat → Code → Bool
  | _, [] => true
  | a, n :: rest => n.addr == a && n.next == a + n.bytes.length && contiguous n.next rest

def lastAddr : Code → Nat
  | [] => 0
  | [n] => n.next
  | _ :: rest => lastAddr rest

/-- The unique physical epilogue: `mov rsp,rbp` at the epilogue address, then
POP and RET reached only by its own fallthrough, ending the body. -/
def epilogueExact (image : Image) (code : Code) : Bool :=
  let e := epilogueAddr image
  match fetch code e, fetch code (e + 3), fetch code (e + 4) with
  | some m, some p, some r =>
    m.op == .movRspRbp && m.next == e + 3 && p.op == .popRbp && p.next == e + 4 &&
      r.op == .ret && r.next == e + 5
  | _, _, _ => false

def wellFormed (image : Image) (code : Code) : Bool :=
  contiguous image.base code && lastAddr code == bodyEnd image &&
  code.all (nodeOK image code) && epilogueExact image code &&
  (decide (image.trap < image.base) || decide (bodyEnd image ≤ image.trap)) &&
  image.epilogue + 5 == image.bytes.length

def decode (image : Image) : Option Code := do
  let code ← decodeFrom image.frameBytes image.bytes.length image.base image.bytes
  if wellFormed image code then some code else none

/-- Full exact encoding coverage: concatenated node bytes are the image, nodes
are contiguous from the body base, and each node's operation is the decoder's
reading of a byte stream beginning with exactly its bytes. -/
def Encodes (image : Image) (code : Code) : Prop :=
  (code.map Node.bytes).flatten = image.bytes ∧
  contiguous image.base code = true ∧
  ∀ n ∈ code, ∃ rest, decodeOne image.frameBytes n.addr (n.bytes ++ rest) = some (n.op, n.bytes.length)

/-- Structural conditions; no assertion that physical hardware obeys the model. -/
def CodeWellFormed (image : Image) (code : Code) : Prop :=
  lastAddr code = bodyEnd image ∧
  (∀ n ∈ code, n.addr < n.next) ∧
  (∀ n ∈ code, isEpilogueOp n.op = false → ∀ r ∈ writes n.op, protectedReg r = false) ∧
  (∀ n ∈ code, ∀ t, target? n.op = some t → t ≠ image.trap →
      n.addr < t ∧ isAddr code t = true ∧ interior image t = false) ∧
  (∀ n ∈ code, ∀ cc t, n.op = .jcc cc t → t ≠ image.trap) ∧
  epilogueExact image code = true ∧
  (image.trap < image.base ∨ bodyEnd image ≤ image.trap)

theorem decodeFrom_sound {fb : Nat} : ∀ {fuel addr bs code},
    decodeFrom fb fuel addr bs = some code →
    (code.map Node.bytes).flatten = bs ∧ contiguous addr code = true ∧
    ∀ n ∈ code, ∃ rest, decodeOne fb n.addr (n.bytes ++ rest) = some (n.op, n.bytes.length)
  | _, _, [], code, h => by
    simp only [decodeFrom, Option.some.injEq] at h
    subst h; simp [contiguous]
  | 0, _, _ :: _, _, h => by simp [decodeFrom] at h
  | fuel + 1, addr, b :: bs, code, h => by
    simp only [decodeFrom, Option.bind_eq_bind] at h
    cases hd : decodeOne fb addr (b :: bs) with
    | none => simp [hd] at h
    | some pair =>
      obtain ⟨op, len⟩ := pair
      simp only [hd, Option.some_bind] at h
      split at h
      · rename_i bounds
        cases hr : decodeFrom fb fuel (addr + len) ((b :: bs).drop len) with
        | none => simp [hr] at h
        | some rest =>
          simp only [hr, Option.some_bind, Option.some.injEq] at h
          subst h
          obtain ⟨flat, cont, each⟩ := decodeFrom_sound hr
          have takeLen : ((b :: bs).take len).length = len := by
            simp only [List.length_take]; exact Nat.min_eq_left bounds.2
          refine ⟨?_, ?_, ?_⟩
          · simp only [List.map_cons, List.flatten_cons, flat, List.take_append_drop]
          · simp only [contiguous, beq_self_eq_true, takeLen, Bool.true_and]
            exact cont
          · intro n member
            cases List.mem_cons.mp member with
            | inl same =>
              subst same
              refine ⟨(b :: bs).drop len, ?_⟩
              simp only [List.take_append_drop, takeLen, hd]
            | inr tail => exact each n tail
      · simp at h

theorem contiguous_next : ∀ {a code}, contiguous a code = true →
    ∀ n ∈ code, n.addr < n.next ∨ n.bytes = []
  | _, [], _ => by simp
  | a, m :: rest, h => by
    simp only [contiguous, Bool.and_eq_true, beq_iff_eq] at h
    intro n member
    cases List.mem_cons.mp member with
    | inl same =>
      subst same
      cases hb : n.bytes with
      | nil => exact Or.inr rfl
      | cons _ _ => left; rw [h.1.2, h.1.1, hb]; simp
    | inr tail => exact contiguous_next h.2 n tail

theorem decode_sound (image : Image) (code : Code)
    (decoded : decode image = some code) :
    Encodes image code ∧ CodeWellFormed image code := by
  simp only [decode, Option.bind_eq_bind] at decoded
  cases hf : decodeFrom image.frameBytes image.bytes.length image.base image.bytes with
  | none => simp [hf] at decoded
  | some c =>
    simp only [hf, Option.some_bind] at decoded
    split at decoded
    · rename_i wf
      simp only [Option.some.injEq] at decoded
      subst decoded
      obtain ⟨flat, cont, each⟩ := decodeFrom_sound hf
      simp only [wellFormed, Bool.and_eq_true, beq_iff_eq, Bool.or_eq_true,
        decide_eq_true_eq, List.all_eq_true] at wf
      obtain ⟨⟨⟨⟨⟨_, last⟩, nodes⟩, epi⟩, trapOut⟩, _⟩ := wf
      refine ⟨⟨flat, cont, each⟩, last, ?_, ?_, ?_, ?_, epi, trapOut⟩
      · intro n member
        have h := nodes n member
        simp only [nodeOK, Bool.and_eq_true, decide_eq_true_eq] at h
        exact h.1.1
      · intro n member notEpi r written
        have h := nodes n member
        simp only [nodeOK, Bool.and_eq_true, notEpi, if_false, Bool.false_eq_true,
          List.all_eq_true, Bool.not_eq_true'] at h
        exact h.1.2.1 r written
      · intro n member t ht notTrap
        have h := (nodes n member)
        simp only [nodeOK, Bool.and_eq_true] at h
        have h2 := h.2
        rw [ht] at h2
        cases hop : n.op <;> simp only [target?, hop, reduceCtorEq] at ht
        all_goals
          simp only [Option.some.injEq] at ht
          subst ht
          simp only [hop, Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq, decide_eq_true_eq,
            Bool.not_eq_true', bne_iff_ne, ne_eq] at h2
          first
          | exact ⟨h2.1.1.1, h2.1.1.2, h2.1.2⟩
          | (rcases h2 with h2 | h2
             · exact absurd h2 notTrap
             · exact ⟨h2.1.1.1, h2.1.1.2, h2.1.2⟩)
      · intro n member cc t hop same
        have h := (nodes n member)
        simp only [nodeOK, Bool.and_eq_true, hop, target?] at h
        simp only [Bool.and_eq_true, decide_eq_true_eq, bne_iff_ne, ne_eq] at h
        exact h.2.2 same
    · simp at decoded

end Vva.SemByte
