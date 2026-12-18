import Scalar
open Vva

namespace SafetyControls

def good : Body 2 := ⟨[.lit 0 42, .transfer 1 0], 1⟩
def moved : Body 2 := ⟨[.lit 0 42, .transfer 1 0], 0⟩
def duplicateOperand : Body 2 := ⟨[.lit 0 7, .binary 1 .xor 0 0], 1⟩

def leftover : Body 2 := ⟨[.lit 0 1, .lit 1 2], 1⟩

example : admit leftover = false := by decide
example : admit good = true := by decide
example : denote good = some 42 := by decide
example : admit moved = false := by decide
example : denote moved = none := by decide
example : admit duplicateOperand = false := by decide

#print axioms initialization_safety

end SafetyControls
