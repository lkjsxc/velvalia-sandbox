import HttpFramingRun

namespace Vva.HttpRejection.Framing

/-- A supported request line has no bare CR or LF. The strict splitter
    therefore reaches the first header on the original wire. -/
theorem supportedLine_frame (valid : SupportedLine line) (headers : Bytes)
    (width : (line ++ crlf ++ headers).length < 2^64) :
    Returns crlfPath (line ++ crlf ++ headers) 0 (.variant 0 (.pair
      (.view 0 line.length) (.view (line.length + 2) (line ++ crlf ++ headers).length))) 0 := by
  obtain ⟨method, target, version, shape, _, tokens, _, visible, versions⟩ := valid
  have absent (b : UInt8) (breakByte : b = 13 ∨ b = 10) : b ∉ line := by
    have badToken : token b = false := by rcases breakByte with h | h <;> subst b <;> decide
    have badTarget : (32 < b.toNat && b.toNat < 127) = false := by
      rcases breakByte with h | h <;> subst b <;> decide
    have badMethod : b ∉ method := by
      intro mem
      have h := List.all_eq_true.mp tokens b mem
      simp [badToken] at h
    have badPath : b ∉ target := by
      intro mem
      have h := List.all_eq_true.mp visible b mem
      change (32 < b.toNat && b.toNat < 127) = true at h
      simp [badTarget] at h
    rw [shape]
    rcases breakByte with h | h <;> subst b <;> rcases versions with h | h <;> subst version <;>
      simp [badMethod, badPath] <;> decide
  have noCR := absent 13 (Or.inl rfl)
  have noLF := absent 10 (Or.inr rfl)
  have framed : NoCrlf line := by
    intro pre rest h
    apply noCR
    simp [h, crlf]
  simpa [noCR, noLF] using framedLine line headers framed width

#print axioms supportedLine_frame
end Vva.HttpRejection.Framing
