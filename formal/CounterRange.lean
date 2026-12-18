import CounterGood
import CounterBinding
open Vva Vva.CounterIR Good
set_option maxRecDepth 16384
set_option maxHeartbeats 0

/-! Symbolic cuts through the emitted short-circuit range guard. Each cut
    checks every live local, its value and the active branch stack. -/

namespace CounterRange

def makeFn := (program[makeSlot]?).getD ⟨#[],[]⟩
def frame (arms : List Bool) (live : List (Nat × Val)) : Frame :=
  let slots := live.foldl (fun a (i,v) => a.set! i (some v)) (Array.replicate makeFn.types.size none)
  ⟨makeFn.types,slots,{},arms,.running,[]⟩
def tailAt (n : Nat) (f : Frame) := finishRows (fun _ _ _ => none) (makeFn.code.drop n) f
theorem cut (i n : Nat) (a b : Frame)
    (verified : executePrefix (fun _ _ _ => none) ((makeFn.code.drop i).take n) a = some b) :
    tailAt i a = tailAt (i+n) b := by
  simpa only [tailAt,List.drop_drop,Nat.add_comm n i] using
    cutRows (fun _ _ _ => none) (makeFn.code.drop i) n a b verified

def arg (w : Word) := frame [] [(0,.word w)]
def sign (w : Word) (b : Bool) := frame [] [(0,.word w),(2,.word 0),(4,.bit b)]
def limit (w : Word) (b : Bool) := frame [true] [(0,.word w),(2,.word 0),(8,.word 256),(10,.bit b)]
def invalid (w : Word) := frame [] [(0,.word w),(2,.word 0),(5,.bit true)]
def panicking (w : Word) := frame [true] [(0,.word w)]
def err : Option Result := some ⟨.trapped (.explicit ⟨makeSlot,17,"@4:41"⟩ "counter input out of range"),{},[]⟩

private theorem signCut (w : Word) : tailAt 0 (arg w) = tailAt 4 (sign w (decide (w.toInt < 0))) :=
  cut 0 4 _ _ (by rfl)
private theorem negative (w : Word) : tailAt 4 (sign w true) = tailAt 15 (invalid w) :=
  cut 4 11 _ _ (by rfl)
private theorem limitCut (w : Word) :
    tailAt 4 (sign w false) = tailAt 12 (limit w (decide (w.toInt > 256))) :=
  cut 4 8 _ _ (by rfl)
private theorem tooLarge (w : Word) : tailAt 12 (limit w true) = tailAt 15 (invalid w) :=
  cut 12 3 _ _ (by rfl)
private theorem outOfRange (w : Word) : tailAt 15 (invalid w) = err :=
  (cut 15 2 _ (panicking w) (by rfl)).trans (show tailAt 17 (panicking w) = err by rfl)

theorem outside (w : Word) (h : 256 < w.toNat) : factory program w = err := by
  have branches : tailAt 4 (sign w (decide (w.toInt < 0))) = tailAt 15 (invalid w) := by
    by_cases neg : w.toInt < 0
    · simpa only [decide_eq_true neg] using negative w
    · have big : w.toInt > 256 := by
        simp only [BitVec.toInt] at neg ⊢
        split at neg <;> rename_i hc
        · simp [hc]; omega
        · have hw := w.isLt
          simp [hc] at *
          omega
      simpa only [decide_eq_false neg] using
        ((show tailAt 4 (sign w false) = tailAt 12 (limit w true) by
          simpa only [decide_eq_true big] using limitCut w).trans (tooLarge w))
  exact (signCut w).trans (branches.trans (outOfRange w))
#print axioms outside
end CounterRange
