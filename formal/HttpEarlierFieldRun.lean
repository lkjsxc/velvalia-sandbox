import HttpFieldComposition
import HttpOwnedTextRun

namespace Vva.HttpRejection.EarlierField

/-- The initial field frame holds these saved flags and optional owners.
    Byte strings here denote the contents of live shared or owned storage. -/
structure Input where
  name : Bytes
  trimmed : Bytes
  host : Bool
  count : Option Nat
  authorization : Option Bytes
  desk : Option Bytes
  eventId : Option Bytes
  close : Bool
  keepAlive : Bool

structure Results where
  authority : Bool
  count : Option Nat
  flags : Option Framing.ConnectionFlags

private def decimalResult : Option Nat → Framing.Data
  | none => Decimal.errorResult
  | some n => .variant 0 (.word n)

private def matched (name : Bytes) (pc : Nat) : Bool :=
  (FieldCompare.dispatch.find? (·.call == pc)).any fun arm =>
    name.map FieldCallees.asciiLower == arm.name.toUTF8.data.toList

/-- The sealed UTF-8 operation returns a tag on every finite live view.
    The copy and wrapper preserve those bytes through validation. -/
def replies (i : Input) (r : Results) (utf8 : Bytes → Bool) : Question → Bool
  | .matched pc => matched i.name pc
  | .stored 197 => i.host
  | .stored 211 => i.close
  | .stored 213 => i.keepAlive
  | .occupied 199 => i.count.isSome
  | .occupied 205 => i.authorization.isSome
  | .occupied 207 => i.desk.isSome
  | .occupied 209 => i.eventId.isSome
  | .accepted 687 => r.authority
  | .accepted 783 => r.count.isSome
  | .accepted 910 | .accepted 1011 | .accepted 1112 => utf8 i.trimmed
  | .accepted 1172 => r.flags.isSome
  | _ => false

structure CalleeRuns (v : Verified) (i : Input) (r : Results) : Prop where
  token : ∀ b, v.leaves.token.eval b = some (Vva.HttpRejection.token b)
  lower : ∀ b, v.leaves.names.classifier.evalWord b = some (FieldCallees.asciiLower b).toNat
  compare : ∀ a ∈ FieldCompare.dispatch, Framing.OptionFlag FieldCallees.asciiLower i.name
    a.name.toUTF8.data.toList false (matched i.name a.call)
  host : Authority.Runs v.leaves.authority.machine i.trimmed r.authority .entry
  number : Decimal.FromEntry i.trimmed (decimalResult r.count)
  countFits : ∀ n ∈ r.count, n < 2^64
  copy : OwnedText.CopyRun i.trimmed 0 [] i.trimmed
  connection : Framing.ConnectionRun FieldCallees.asciiLower i.trimmed 0 (false,false) r.flags

private theorem literalAt (a : FieldCompare.Arm) (ha : a ∈ FieldCompare.dispatch) (name : Bytes) :
    matched name a.call = (name.map FieldCallees.asciiLower == a.name.toUTF8.data.toList) := by
  simp only [FieldCompare.dispatch,List.mem_cons,List.not_mem_nil,or_false] at ha
  rcases ha with h | h | h | h | h | h | h | h <;> subst a <;> rfl

theorem Verified.field_total (v : Verified) (i : Input) (utf8 : Bytes → Bool)
    (nameWidth : i.name.length < 2^64) (valueWidth : i.trimmed.length < 2^64) :
    ∃ r, CalleeRuns v i r ∧
      Execution (step v.body) (replies i r utf8) v.body.entry (expected.eval (replies i r utf8)) := by
  obtain ⟨host,hostRun⟩ := v.leaves.authority.total i.trimmed valueWidth
  obtain ⟨flags,connRun⟩ := Framing.connectionOptions_total FieldCallees.asciiLower i.trimmed valueWidth
  obtain ⟨answer,allowed,numRun⟩ := Decimal.number_total i.trimmed valueWidth
  have count : ∃ n : Option Nat, Decimal.FromEntry i.trimmed (decimalResult n) ∧ ∀ k ∈ n, k < 2^64 := by
    rcases allowed with h | ⟨n,small,h⟩ <;> subst answer
    · exact ⟨none,numRun,by simp⟩
    · exact ⟨some n,numRun,by simpa using small⟩
  obtain ⟨n,number,fits⟩ := count
  let r : Results := ⟨host,n,flags⟩
  refine ⟨r,?_,v.exec _⟩
  refine ⟨v.leaves.token.tokenOnByte v.leaves.tokenChecked,
    FieldCallees.lowerOnByte _ v.leaves.names.agrees,?_,hostRun,number,fits,
    OwnedText.copy_exact i.trimmed valueWidth,connRun⟩
  intro a ha
  rw [literalAt a ha]
  exact (v.leaves.names.comparison i.name a nameWidth).2

#print axioms Verified.field_total
end Vva.HttpRejection.EarlierField
