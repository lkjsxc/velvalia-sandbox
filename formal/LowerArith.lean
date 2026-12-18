import IRStep

/-! Independent mathematical x86-64 arithmetic and flag semantics.
Their correspondence to the physical ISA is an explicit modeling boundary.
No machine instruction definition invokes the IR transition relation. -/
namespace Vva.LowerArith
open IRStep

def modulus : Nat := 2^64
def signedLimit : Int := 2^63

structure Flags where
  carry : Bool
  overflow : Bool
  zero : Option Bool
  deriving DecidableEq, Repr

structure Result where
  low : Word
  high : Option Word
  flags : Flags
  deriving DecidableEq, Repr

def signedOverflow (n : Int) : Bool :=
  decide (n < -signedLimit ∨ signedLimit ≤ n)

/-- ADD's carry is unsigned; overflow uses the signed interpretation. -/
def add64 (x y : Word) : Result :=
  ⟨x + y, none, ⟨decide (modulus ≤ x.toNat + y.toNat),
    signedOverflow (x.toInt + y.toInt), some (decide (x + y = 0))⟩⟩

/-- SUB's carry is unsigned borrow. -/
def sub64 (x y : Word) : Result :=
  ⟨x - y, none, ⟨decide (x.toNat < y.toNat),
    signedOverflow (x.toInt - y.toInt), some (decide (x - y = 0))⟩⟩

/-- Two-operand IMUL retains the low product; its ZF is undefined. -/
def imul64 (x y : Word) : Result :=
  let overflow := signedOverflow (x.toInt * y.toInt)
  ⟨x * y, none, ⟨overflow, overflow, none⟩⟩

def mulHigh (x y : Word) : Word :=
  BitVec.ofNat 64 ((x.toNat * y.toNat) / modulus)

/-- MUL writes RDX:RAX. Undefined ZF is represented by none. -/
def mul64 (x y : Word) : Result :=
  let hi := mulHigh x y
  let overflow := decide (hi ≠ 0)
  ⟨x * y, some hi, ⟨overflow, overflow, none⟩⟩

/-- TEST RDX,RDX is the actual emitted unsigned-multiply check. -/
def test64 (x : Word) : Flags := ⟨false, false, some (decide (x = 0))⟩

def nativeChecked (signed : Bool) (op : Arith) (x y : Word) : Option Word :=
  match op with
  | .add =>
    let r := add64 x y
    if (if signed then r.flags.overflow else r.flags.carry) then none else some r.low
  | .sub =>
    let r := sub64 x y
    if (if signed then r.flags.overflow else r.flags.carry) then none else some r.low
  | .mul =>
    if signed then
      let r := imul64 x y
      if r.flags.overflow then none else some r.low
    else
      let r := mul64 x y
      if (test64 (mulHigh x y)).zero = some true then some r.low else none

def scalarTy (signed : Bool) : Ty := if signed then .i64 else .usize

theorem product_fits_double_word (x y : Word) :
    x.toNat * y.toNat < modulus * modulus := by
  exact Nat.mul_lt_mul_of_lt_of_le x.isLt (Nat.le_of_lt y.isLt) (by decide)

theorem mul_high_nat (x y : Word) :
    (mulHigh x y).toNat = (x.toNat * y.toNat) / modulus := by
  rw [mulHigh, BitVec.toNat_ofNat, Nat.mod_eq_of_lt]
  exact (Nat.div_lt_iff_lt_mul (by decide : 0 < modulus)).mpr
    (product_fits_double_word x y)

theorem mul_high_zero_iff (x y : Word) :
    mulHigh x y = 0 ↔ x.toNat * y.toNat < modulus := by
  rw [BitVec.toNat_eq, mul_high_nat]
  change (x.toNat * y.toNat) / modulus = 0 ↔ x.toNat * y.toNat < modulus
  constructor
  · intro h
    have hdiv : (x.toNat * y.toNat) / modulus < 1 := by rw [h]; decide
    have hp := (Nat.div_lt_iff_lt_mul (by decide : 0 < modulus)).mp hdiv
    simpa using hp
  · intro h
    exact Nat.div_eq_of_lt h

theorem mul_test_zero_iff (x y : Word) :
    (test64 (mulHigh x y)).zero = some true ↔
      x.toNat * y.toNat < modulus := by
  simp only [test64, Option.some.injEq, decide_eq_true_eq]
  exact mul_high_zero_iff x y

theorem mul_carry_iff (x y : Word) :
    (mul64 x y).flags.carry = true ↔ modulus ≤ x.toNat * y.toNat := by
  simp only [mul64, decide_eq_true_eq]
  change (¬ mulHigh x y = (0 : Word)) ↔ modulus ≤ x.toNat * y.toNat
  rw [mul_high_zero_iff]
  exact Nat.not_lt

private theorem ofInt_sub (a b : Int) :
    BitVec.ofInt 64 (a - b) = BitVec.ofInt 64 a - BitVec.ofInt 64 b := by
  rw [Int.sub_eq_add_neg, BitVec.ofInt_add, BitVec.ofInt_neg,
    BitVec.add_neg_eq_sub]

theorem signed_add_result (x y : Word) :
    (add64 x y).low = BitVec.ofInt 64 (x.toInt + y.toInt) := by
  simp [add64, BitVec.ofInt_add]

theorem signed_sub_result (x y : Word) :
    (sub64 x y).low = BitVec.ofInt 64 (x.toInt - y.toInt) := by
  simp [sub64, ofInt_sub]

theorem signed_mul_result (x y : Word) :
    (imul64 x y).low = BitVec.ofInt 64 (x.toInt * y.toInt) := by
  simp [imul64, BitVec.ofInt_mul]

theorem unsigned_add_result (x y : Word) :
    (add64 x y).low =
      BitVec.ofInt 64 (Int.ofNat x.toNat + Int.ofNat y.toNat) := by
  simp [add64, BitVec.ofInt_add]

theorem unsigned_sub_result (x y : Word) :
    (sub64 x y).low =
      BitVec.ofInt 64 (Int.ofNat x.toNat - Int.ofNat y.toNat) := by
  simp [sub64, ofInt_sub]

theorem unsigned_mul_result (x y : Word) :
    (mul64 x y).low =
      BitVec.ofInt 64 (Int.ofNat x.toNat * Int.ofNat y.toNat) := by
  simp [mul64, BitVec.ofInt_mul]

private theorem guard_result (bad good : Bool) (w : Word)
    (h : bad = false ↔ good = true) :
    (if bad then none else some w) = (if good then some w else none) := by
  cases bad <;> cases good <;> simp_all

private theorem signed_guard (n : Int) :
    signedOverflow n = false ↔ inWord .i64 n = true := by
  simp [signedOverflow, signedLimit, inWord] <;> omega

theorem native_checked_signed (op : Arith) (x y : Word) :
    nativeChecked true op x y = checkedWord .i64 op x y := by
  cases op with
  | add =>
    change (if signedOverflow (x.toInt + y.toInt) then none else some (x+y)) =
      (if inWord .i64 (x.toInt + y.toInt) then
        some (BitVec.ofInt 64 (x.toInt + y.toInt)) else none)
    rw [← signed_add_result]
    exact guard_result _ _ _ (signed_guard _)
  | sub =>
    change (if signedOverflow (x.toInt - y.toInt) then none else some (x-y)) =
      (if inWord .i64 (x.toInt - y.toInt) then
        some (BitVec.ofInt 64 (x.toInt - y.toInt)) else none)
    rw [← signed_sub_result]
    exact guard_result _ _ _ (signed_guard _)
  | mul =>
    change (if signedOverflow (x.toInt * y.toInt) then none else some (x*y)) =
      (if inWord .i64 (x.toInt * y.toInt) then
        some (BitVec.ofInt 64 (x.toInt * y.toInt)) else none)
    rw [← signed_mul_result]
    exact guard_result _ _ _ (signed_guard _)

private theorem unsigned_nat_range (n : Nat) :
    inWord .usize (Int.ofNat n) = decide (n < modulus) := by
  simp [inWord, modulus]
  exact Int.ofNat_lt

private theorem unsigned_add_guard (x y : Word) :
    decide (modulus ≤ x.toNat + y.toNat) = false ↔
      inWord .usize (Int.ofNat x.toNat + Int.ofNat y.toNat) = true := by
  change decide (modulus ≤ x.toNat + y.toNat) = false ↔
    inWord .usize (Int.ofNat (x.toNat + y.toNat)) = true
  rw [unsigned_nat_range]
  simp

private theorem unsigned_sub_guard (x y : Word) :
    decide (x.toNat < y.toNat) = false ↔
      inWord .usize (Int.ofNat x.toNat - Int.ofNat y.toNat) = true := by
  change decide (x.toNat < y.toNat) = false ↔
    decide (0 ≤ (x.toNat : Int) - (y.toNat : Int) ∧
      (x.toNat : Int) - (y.toNat : Int) < (modulus : Int)) = true
  simp only [decide_eq_false_iff_not, Nat.not_lt, decide_eq_true_eq]
  constructor
  · intro h
    refine ⟨Int.sub_nonneg_of_le (Int.ofNat_le.mpr h), ?_⟩
    exact Int.lt_of_le_of_lt (Int.sub_le_self _ (Int.ofNat_zero_le _))
      (Int.ofNat_lt.mpr x.isLt)
  · intro h
    exact Int.ofNat_le.mp (Int.le_of_sub_nonneg h.1)

private theorem unsigned_mul_guard (x y : Word) :
    x.toNat * y.toNat < modulus ↔
      inWord .usize (Int.ofNat x.toNat * Int.ofNat y.toNat) = true := by
  change x.toNat * y.toNat < modulus ↔
    inWord .usize (Int.ofNat (x.toNat * y.toNat)) = true
  rw [unsigned_nat_range]
  simp

theorem native_checked_unsigned (op : Arith) (x y : Word) :
    nativeChecked false op x y = checkedWord .usize op x y := by
  cases op with
  | add =>
    change (if decide (modulus ≤ x.toNat + y.toNat) then none else some (x+y)) =
      (if inWord .usize (Int.ofNat x.toNat + Int.ofNat y.toNat) then
        some (BitVec.ofInt 64 (Int.ofNat x.toNat + Int.ofNat y.toNat)) else none)
    rw [← unsigned_add_result]
    exact guard_result _ _ _ (unsigned_add_guard x y)
  | sub =>
    change (if decide (x.toNat < y.toNat) then none else some (x-y)) =
      (if inWord .usize (Int.ofNat x.toNat - Int.ofNat y.toNat) then
        some (BitVec.ofInt 64 (Int.ofNat x.toNat - Int.ofNat y.toNat)) else none)
    rw [← unsigned_sub_result]
    exact guard_result _ _ _ (unsigned_sub_guard x y)
  | mul =>
    change (if (test64 (mulHigh x y)).zero = some true then some (x*y) else none) =
      (if inWord .usize (Int.ofNat x.toNat * Int.ofNat y.toNat) then
        some (BitVec.ofInt 64 (Int.ofNat x.toNat * Int.ofNat y.toNat)) else none)
    rw [← unsigned_mul_result]
    simp only [mul_test_zero_iff, unsigned_mul_guard, mul64]
/-- All word pairs, both scalar interpretations and all admitted operations. -/
theorem native_checked_correct (signed : Bool) (op : Arith) (x y : Word) :
    nativeChecked signed op x y = checkedWord (scalarTy signed) op x y := by
  cases signed
  · exact native_checked_unsigned op x y
  · exact native_checked_signed op x y

theorem native_trap_iff (signed : Bool) (op : Arith) (x y : Word) :
    nativeChecked signed op x y = none ↔
      inWord (scalarTy signed)
        (mathArith op (wordInt (scalarTy signed) x)
          (wordInt (scalarTy signed) y)) = false := by
  rw [native_checked_correct]
  simp [checkedWord]

theorem unsigned_sub_underflow (x y : Word) :
    nativeChecked false .sub x y = none ↔ x.toNat < y.toNat := by
  simp [nativeChecked, sub64]

theorem signed_max_add_one :
    nativeChecked true .add (BitVec.ofInt 64 (2^63-1)) 1 = none := by decide
theorem signed_min_sub_one :
    nativeChecked true .sub (BitVec.ofInt 64 (-(2^63))) 1 = none := by decide
theorem signed_min_mul_negative_one :
    nativeChecked true .mul (BitVec.ofInt 64 (-(2^63))) (BitVec.ofInt 64 (-1)) =
      none := by decide

#print axioms product_fits_double_word
#print axioms mul_high_nat
#print axioms mul_high_zero_iff
#print axioms mul_test_zero_iff
#print axioms mul_carry_iff
#print axioms signed_add_result
#print axioms signed_sub_result
#print axioms signed_mul_result
#print axioms unsigned_add_result
#print axioms unsigned_sub_result
#print axioms unsigned_mul_result
#print axioms unsigned_add_guard
#print axioms unsigned_sub_guard
#print axioms unsigned_nat_range
#print axioms unsigned_mul_guard
#print axioms native_checked_signed
#print axioms native_checked_unsigned
#print axioms native_checked_correct
#print axioms native_trap_iff
#print axioms unsigned_sub_underflow
#print axioms signed_max_add_one
#print axioms signed_min_sub_one
#print axioms signed_min_mul_negative_one

end Vva.LowerArith
