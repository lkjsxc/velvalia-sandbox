import CallRules

namespace Vva.Calls

inductive ImportProposition where
  | firstArgument
  | zero
  deriving DecidableEq

def ImportProposition.inputs : ImportProposition → List Expr
  | .firstArgument => [.arg 0, .arg 1]
  | .zero => [.arg 0]

def ImportProposition.expected (ρ : Nat → Word) : ImportProposition → Word
  | .firstArgument => ρ 0
  | .zero => 0

def ImportProposition.accepts : ImportProposition → Expr → Bool
  | .firstArgument, value => value == .arg 0
  | .zero, .lit value => value == 0
  | .zero, .bin .xor left right => left == right
  | .zero, _ => false

theorem ImportProposition.accepts_sound (law : ImportProposition) (value : Expr)
    (accepted : law.accepts value = true) (ρ : Nat → Word) :
    value.eval ρ = law.expected ρ := by
  cases law with
  | firstArgument =>
    simp only [accepts, beq_iff_eq] at accepted
    rw [accepted]
    rfl
  | zero =>
    cases value with
    | arg => simp [accepts] at accepted
    | lit value => simpa [accepts, Expr.eval, expected] using accepted
    | bin op left right =>
      cases op <;> simp [accepts] at accepted
      simp [accepted, Expr.eval, Bin.eval, expected]

def importResult (lines : List String) (target : Nat) (law : ImportProposition) : Option Expr := do
  let functions ← parseProgram lines
  run Expr.lit Expr.bin functions functions.length target law.inputs

def certifiesImport (lines : List String) (target : Nat) (law : ImportProposition) : Bool :=
  (importResult lines target law).any law.accepts

theorem certified_import (lines : List String) (target : Nat) (law : ImportProposition)
    (certificate : certifiesImport lines target law = true) :
    ∃ functions, parseProgram lines = some functions ∧ ∀ ρ word,
      Returns functions target (law.inputs.map (Expr.eval ρ)) word ↔ word = law.expected ρ := by
  cases result : importResult lines target law with
  | none => simp [certifiesImport, result] at certificate
  | some value =>
    have accepted : law.accepts value = true := by simpa [certifiesImport, result] using certificate
    have cert : certifies lines target law.inputs value = true := by
      cases parsed : parseProgram lines with
      | none => simp [importResult, parsed] at result
      | some functions =>
        simp [importResult, parsed] at result
        simp [certifies, parsed, result]
    obtain ⟨functions, parsed, returns⟩ := certified_return lines target law.inputs value cert
    exact ⟨functions, parsed, fun ρ word => by rw [← law.accepts_sound value accepted ρ]; exact returns ρ word⟩

#print axioms certified_import
end Vva.Calls
