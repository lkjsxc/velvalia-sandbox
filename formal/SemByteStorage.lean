import LowerParamStorage

/-! Symbolic words, little-endian byte memory and RBP-relative frame cells
for the Rank 3 semantic-to-byte proof. Natural addresses denote 64-bit
addresses only under the explicit bounds of a valid `Frame`; mapping,
permissions and absence of interference are entry premises, not facts this
total memory function manufactures. -/
namespace Vva.SemByte
open IRStep

abbrev Word := BitVec 64
abbrev Byte := BitVec 8
abbrev Reg := Fin 16
abbrev Loc := Vva.LowerParamStorage.Loc
abbrev Inputs := Loc → Word
abbrev Memory := Nat → Byte

inductive Expr where
  | input (loc : Loc)
  | literal (word : Word)
  | add64 (left right : Expr)
  deriving DecidableEq, Repr

def evalExpr (ρ : Inputs) : Expr → Word
  | .input loc => ρ loc
  | .literal word => word
  | .add64 left right => evalExpr ρ left + evalExpr ρ right

/-- The signed checked-i64 range of the mathematical sum. -/
def FitsAdd (ρ : Inputs) (left right : Expr) : Prop :=
  -(2^63 : Int) ≤ (evalExpr ρ left).toInt + (evalExpr ρ right).toInt ∧
  (evalExpr ρ left).toInt + (evalExpr ρ right).toInt < 2^63

def fitsAdd (ρ : Inputs) (left right : Expr) : Bool :=
  inWord .i64 ((evalExpr ρ left).toInt + (evalExpr ρ right).toInt)

theorem fitsAdd_iff (ρ : Inputs) (left right : Expr) :
    fitsAdd ρ left right = true ↔ FitsAdd ρ left right := by
  simp [fitsAdd, FitsAdd, inWord]

/-! ## Byte memory -/

def byteOf (w : Word) (i : Nat) : Byte := BitVec.ofNat 8 (w.toNat / 256^i)

def load64 (mem : Memory) (a : Nat) : Word :=
  BitVec.ofNat 64 ((mem a).toNat + 256 * ((mem (a+1)).toNat + 256 * ((mem (a+2)).toNat +
    256 * ((mem (a+3)).toNat + 256 * ((mem (a+4)).toNat + 256 * ((mem (a+5)).toNat +
    256 * ((mem (a+6)).toNat + 256 * (mem (a+7)).toNat)))))))

def store64 (mem : Memory) (a : Nat) (w : Word) : Memory :=
  fun j => if a ≤ j ∧ j < a + 8 then byteOf w (j - a) else mem j

private theorem digits (n : Nat) (h : n < 2^64) :
    n % 256 + 256 * (n / 256 % 256 + 256 * (n / 65536 % 256 + 256 * (n / 16777216 % 256 +
      256 * (n / 4294967296 % 256 + 256 * (n / 1099511627776 % 256 +
      256 * (n / 281474976710656 % 256 + 256 * (n / 72057594037927936 % 256))))))) = n := by
  omega

theorem store64_at (mem : Memory) (a : Nat) (w : Word) (i : Nat) (h : i < 8) :
    store64 mem a w (a + i) = byteOf w i := by
  simp only [store64]
  rw [if_pos ⟨by omega, by omega⟩, Nat.add_sub_cancel_left]

theorem store_load_same (mem : Memory) (a : Nat) (w : Word) :
    load64 (store64 mem a w) a = w := by
  have hw := w.isLt
  have h0 := store64_at mem a w 0 (by decide)
  rw [Nat.add_zero] at h0
  apply BitVec.eq_of_toNat_eq
  simp only [load64]
  rw [h0, store64_at mem a w 1 (by decide), store64_at mem a w 2 (by decide),
    store64_at mem a w 3 (by decide), store64_at mem a w 4 (by decide),
    store64_at mem a w 5 (by decide), store64_at mem a w 6 (by decide),
    store64_at mem a w 7 (by decide)]
  simp only [byteOf, BitVec.toNat_ofNat, Nat.pow_zero, Nat.div_one, Nat.reducePow]
  rw [digits w.toNat hw]
  exact Nat.mod_eq_of_lt hw

theorem store_load_other (mem : Memory) (a b : Nat) (w : Word)
    (apart : a + 8 ≤ b ∨ b + 8 ≤ a) :
    load64 (store64 mem a w) b = load64 mem b := by
  simp only [load64, store64]
  have e : ∀ i, i < 8 → ¬ (a ≤ b + i ∧ b + i < a + 8) := by intro i hi; omega
  rw [if_neg (by simpa using e 0 (by decide)), if_neg (e 1 (by decide)), if_neg (e 2 (by decide)),
    if_neg (e 3 (by decide)), if_neg (e 4 (by decide)), if_neg (e 5 (by decide)),
    if_neg (e 6 (by decide)), if_neg (e 7 (by decide))]

theorem store_outside (mem : Memory) (a j : Nat) (w : Word)
    (outside : j < a ∨ a + 8 ≤ j) : store64 mem a w j = mem j := by
  simp only [store64]
  rw [if_neg (by omega)]

/-! ## Frame cells -/

/-- Entry frame data. `base` is RBP after setup and `extent` the actual
prologue extent; the caller words are read at `[base, base+16)`. -/
structure Frame where
  base : Nat
  extent : Nat
  callerBP : Word
  returnPC : Word
  context : Word
  stackFloor : Nat
  deriving DecidableEq, Repr

def SlotOK (extent d : Nat) : Prop := 8 ≤ d ∧ d ≤ extent ∧ d % 8 = 0

instance (extent d : Nat) : Decidable (SlotOK extent d) := by
  unfold SlotOK; infer_instance

def InSlot (frame : Frame) (d j : Nat) : Prop :=
  frame.base - d ≤ j ∧ j < frame.base - d + 8

def InLocalFrame (frame : Frame) (j : Nat) : Prop :=
  frame.base - frame.extent ≤ j ∧ j < frame.base

/-- Constructive case split for addresses outside the local frame (avoids
`omega` on a negated conjunction, which would use classical reasoning). -/
theorem outside_cases {frame : Frame} {j : Nat} (h : ¬ InLocalFrame frame j) :
    j < frame.base - frame.extent ∨ frame.base ≤ j :=
  if h1 : j < frame.base - frame.extent then .inl h1
  else .inr (Nat.le_of_not_lt fun h2 => h ⟨Nat.le_of_not_lt h1, h2⟩)

theorem frame_cells_disjoint (frame : Frame) {a b : Nat}
    (space : frame.extent ≤ frame.base)
    (left : SlotOK frame.extent a)
    (right : SlotOK frame.extent b)
    (different : a ≠ b) :
    ∀ j, InSlot frame a j → ¬ InSlot frame b j := by
  intro j ha hb
  unfold SlotOK at left right
  unfold InSlot at ha hb
  omega

theorem slots_apart {extent base a b : Nat} (space : extent ≤ base)
    (left : SlotOK extent a) (right : SlotOK extent b) (different : a ≠ b) :
    base - a + 8 ≤ base - b ∨ base - b + 8 ≤ base - a := by
  unfold SlotOK at left right
  omega

theorem slot_in_frame {extent base d : Nat} (space : extent ≤ base) (ok : SlotOK extent d)
    {j : Nat} (outside : j < base - extent ∨ base ≤ j) :
    j < base - d ∨ base - d + 8 ≤ j := by
  unfold SlotOK at ok
  omega

/-! ## Finite symbolic storage over registers and frame distances -/

abbrev Symbols := Loc → Expr

inductive Action where
  | imm (dst : Loc) (w : Word)
  | mov (dst src : Loc)
  | add (dst src : Loc)
  deriving DecidableEq, Repr

def update (cells : Loc → α) (dst : Loc) (value : α) : Loc → α :=
  fun loc => if loc = dst then value else cells loc

def evalSymbols (ρ : Inputs) (symbols : Symbols) : Inputs :=
  fun loc => evalExpr ρ (symbols loc)

def applyAction (cells : Inputs) : Action → Inputs
  | .imm dst w => update cells dst w
  | .mov dst src => update cells dst (cells src)
  | .add dst src => update cells dst (cells dst + cells src)

def track (symbols : Symbols) : Action → Symbols
  | .imm dst w => update symbols dst (.literal w)
  | .mov dst src => update symbols dst (symbols src)
  | .add dst src => update symbols dst (.add64 (symbols dst) (symbols src))

theorem track_sound (rho : Inputs) (symbols : Symbols) (action : Action) :
    evalSymbols rho (track symbols action) =
      applyAction (evalSymbols rho symbols) action := by
  funext loc
  cases action <;> simp only [track, applyAction, evalSymbols, update] <;>
    split <;> simp [evalExpr]

end Vva.SemByte
