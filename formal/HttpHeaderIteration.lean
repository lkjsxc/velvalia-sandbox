import HttpEarlierFieldRun
import HttpFieldValue

namespace Vva.HttpRejection.HeaderIteration
open Framing

/-- Values carried between headers. The input wire and the unmodified
    request locals are external to these mutable fields. -/
structure Saved where
  host : Bool
  count : Option Nat
  transfer : Bool
  expectFlag : Bool
  authorization : Option Bytes
  desk : Option Bytes
  eventId : Option Bytes
  close : Bool
  keepAlive : Bool

def Saved.input (s : Saved) (name trimmed : Bytes) : EarlierField.Input :=
  ⟨name,trimmed,s.host,s.count,s.authorization,s.desk,s.eventId,s.close,s.keepAlive⟩

/-- Interpret the successful exit's writes using the specific call payloads.
    The reader already compared the slot, tag, payload and flag projection of
    each update with the expected decision tree. -/
def Saved.update (s : Saved) (value : Bytes) (r : EarlierField.Results) (writes : EarlierField.Slots) : Saved :=
  let changed := fun k => (writes.lookup k).isSome
  { host := s.host || changed 197
    count := if changed 199 then r.count else s.count
    transfer := s.transfer || changed 201
    expectFlag := s.expectFlag || changed 203
    authorization := if changed 205 then some value else s.authorization
    desk := if changed 207 then some value else s.desk
    eventId := if changed 209 then some value else s.eventId
    close := s.close || (changed 211 && r.flags.any Prod.fst)
    keepAlive := s.keepAlive || (changed 213 && r.flags.any Prod.snd) }

inductive NamePassed (classify : UInt8 → Option Bool) (name : Bytes) : Nat → Prop
  | exhausted (h : nameStep name i = some .exhausted) : NamePassed classify name i
  | next {i b} (hit : name[i]? = some b) (answer : classify b = some true)
      (advance : nameStep name i = some (.advance (i+1)))
      (fits : (BitVec.ofNat 64 i + 1#64).toNat = i+1) (tail : NamePassed classify name (i+1)) :
      NamePassed classify name i

private theorem namePassed (law : ∀ b, classify b = some (token b)) (all : name.all token = true)
    (width : name.length < 2^64) (i : Nat) : NamePassed classify name i := by
  by_cases inside : i < name.length
  · have atByte := List.getElem?_eq_getElem inside
    have valid := List.all_eq_true.mp all _ (List.getElem_mem inside)
    obtain ⟨advance,fits,_⟩ := nameStep_advance atByte valid width
    exact .next atByte (by rw [law,valid]) advance fits (namePassed law all width (i+1))
  · exact .exhausted (nameStep_exhausted (by omega))
termination_by name.length - i

private theorem firstColon (field : Bytes) (found : (58 : UInt8) ∈ field) :
    ∃ name raw, field = name ++ 58 :: raw ∧ (58 : UInt8) ∉ name := by
  induction field with
  | nil => simp at found
  | cons b bs ih =>
    by_cases first : b = 58
    · exact ⟨[],bs,by simp [first],by simp⟩
    · obtain ⟨n,r,h,no⟩ := ih ((List.mem_cons.mp found).resolve_left (Ne.symm first))
      exact ⟨b :: n,r,by simp [h],by simp [Ne.symm first,no]⟩

private theorem badByte (bytes : Bytes) (failed : bytes.all token = false) :
    ∃ (i : Nat) (b : UInt8), bytes[i]? = some b ∧ token b = false := by
  induction bytes with
  | nil => simp at failed
  | cons b bs ih =>
    cases h : token b with
    | false => exact ⟨0,b,rfl,h⟩
    | true =>
      obtain ⟨i,c,hit,bad⟩ := ih (by simpa [h] using failed)
      exact ⟨i+1,c,hit,bad⟩

private theorem nonemptyTest (h : field ≠ []) :
    FieldCallees.emptyTest.eval field 0 0 = some (.returned (.flag false)) := by
  cases field with
  | nil => contradiction
  | cons _ _ => exact FieldCallees.empty_returns _

abbrev LineOK (field rest : Bytes) :=
  Returns crlfPath (field ++ crlf ++ rest) 0 (.variant 0 (.pair (.view 0 field.length)
    (.view (field.length+2) (field ++ crlf ++ rest).length))) 0

structure Parts (field rest name raw : Bytes) : Prop where
  line : LineOK field rest
  fieldBytes : viewBytes (field ++ crlf ++ rest) 0 field.length = field
  suffix : viewBytes (field ++ crlf ++ rest) (field.length+2) (field ++ crlf ++ rest).length = rest
  split : Returns delimiterPath field 58 (.triple (.view 0 name.length)
    (.view (name.length+1) field.length) (.word 1)) 0
  nameBytes : viewBytes field 0 name.length = name
  rawBytes : viewBytes field (name.length+1) field.length = raw

/-- One nonempty field at the head of the parser's loop. A successful
    continuation carries the exact suffix decoded from this invocation. -/
inductive Visit (v : EarlierField.Verified) (utf8 : Bytes → Bool) (s : Saved) (field rest : Bytes) :
    Option Saved → Prop where
  | bad (ev : BadFieldTrace crlfPath delimiterPath v.leaves.token.eval field rest) : Visit v utf8 s field rest none
  | lineError (ev : Returns crlfPath (field ++ crlf ++ rest) 0 (.variant 1 (.word 400)) 0) :
      Visit v utf8 s field rest none
  | missing (line : LineOK field rest) (split : Returns delimiterPath field 58
      (.triple (.view 0 field.length) (.view 0 0) (.word 0)) 0) : Visit v utf8 s field rest none
  | emptyName (parts : Parts field rest [] raw) : Visit v utf8 s field rest none
  | valueError {name raw lo hi} (parts : Parts field rest name raw) (nonempty : name ≠ [])
      (scan : NamePassed v.leaves.token.eval name 0) (trim : TrimRun raw lo hi)
      (value : Returns fieldValuePath ((raw.drop lo).take (hi-lo)) 0 (.word 0) 0) :
      Visit v utf8 s field rest none
  | validated {name raw lo hi r e} (parts : Parts field rest name raw) (nonempty : name ≠ [])
      (scan : NamePassed v.leaves.token.eval name 0) (trim : TrimRun raw lo hi)
      (value : Returns fieldValuePath ((raw.drop lo).take (hi-lo)) 0 (.word 1) 0)
      (callees : EarlierField.CalleeRuns v (s.input name ((raw.drop lo).take (hi-lo))) r)
      (run : EarlierField.Execution (EarlierField.step v.body)
        (EarlierField.replies (s.input name ((raw.drop lo).take (hi-lo))) r utf8) v.body.entry e) :
      Visit v utf8 s field rest (match e with
        | .error400 _ => none
        | .resume writes => some (s.update ((raw.drop lo).take (hi-lo)) r writes))

private theorem visit_total (v : EarlierField.Verified) (utf8 : Bytes → Bool) (s : Saved)
    (field rest : Bytes) (frame : NoCrlf field)
    (width : (field ++ crlf ++ rest).length < 2^64) :
    ∃ next, Visit v utf8 s field rest next := by
  let law := v.leaves.token.tokenOnByte v.leaves.tokenChecked
  have framing := framedLine field rest frame width
  by_cases bare : 13 ∈ field ∨ 10 ∈ field
  · exact ⟨none,.lineError (by simpa [bare] using framing)⟩
  have line : LineOK field rest := by simpa [LineOK,bare] using framing
  have fieldWidth : field.length < 2^64 := by simp at width; omega
  by_cases found : (58 : UInt8) ∈ field
  · obtain ⟨name,raw,layout,first⟩ := firstColon field found
    have bound : (name ++ 58 :: raw).length < 2^64 := layout ▸ fieldWidth
    have nameWidth : name.length < 2^64 := by simp at bound; omega
    have rawWidth : raw.length < 2^64 := by simp at bound; omega
    have cuts := wireCut field crlf rest
    have parts : Parts field rest name raw := by
      refine ⟨line,cuts.1,cuts.2,?_,?_,?_⟩
      · rw [layout]; exact delimiter_first name raw 58 first bound
      · rw [layout]; simpa using (wireCut name [58] raw).1
      · rw [layout]; simpa using (wireCut name [58] raw).2
    by_cases empty : name = []
    · subst name; exact ⟨none,.emptyName parts⟩
    cases good : name.all token with
    | false =>
      obtain ⟨i,b,hit,invalid⟩ := badByte name good
      have bad : BadField field := ⟨name,raw,by simpa using layout,first,i,b,hit,invalid⟩
      exact ⟨none,.bad (rejectedField frame bad width law)⟩
    | true =>
      have scan := namePassed law good nameWidth 0
      obtain ⟨lo,hi,trim,value⟩ := trimmedFieldValue_total raw rawWidth
      let bytes := (raw.drop lo).take (hi-lo)
      change Returns fieldValuePath bytes 0 (.word (if bytes.all fieldValueByte then 1 else 0)) 0 at value
      cases valid : bytes.all fieldValueByte with
      | false => exact ⟨none,.valueError parts empty scan trim (by simpa [valid] using value)⟩
      | true =>
        have small : bytes.length < 2^64 := by simp only [bytes,List.length_take,List.length_drop]; omega
        obtain ⟨r,calls,run⟩ := v.field_total (s.input name bytes) utf8 nameWidth small
        exact ⟨_,.validated parts empty scan trim (by simpa [valid] using value) calls run⟩
  · exact ⟨none,.missing line (delimiter_missing field 58 found fieldWidth)⟩

inductive Rejects (v : EarlierField.Verified) (utf8 : Bytes → Bool) : Saved → Bytes → Prop where
  | here (nonemptyTest : FieldCallees.emptyTest.eval field 0 0 = some (.returned (.flag false))) (step : Visit v utf8 s field rest none) :
      Rejects v utf8 s (field ++ crlf ++ rest)
  | later (nonemptyTest : FieldCallees.emptyTest.eval field 0 0 = some (.returned (.flag false))) (step : Visit v utf8 s field rest (some next))
      (tail : Rejects v utf8 next rest) : Rejects v utf8 s (field ++ crlf ++ rest)

theorem invalidHeader (v : EarlierField.Verified) (utf8 : Bytes → Bool)
    (frame : HeaderBytes wire fields) (bad : ∃ line ∈ fields, BadField line)
    (width : wire.length < 2^64) (s : Saved) : Rejects v utf8 s wire := by
  induction frame generalizing s with
  | last => simp at bad
  | @field line rest lines nonempty cut _ ih =>
    obtain ⟨target,member,invalid⟩ := bad
    rcases List.mem_cons.mp member with rfl | later
    · exact .here (nonemptyTest nonempty) (.bad (rejectedField cut invalid width (v.leaves.token.tokenOnByte v.leaves.tokenChecked)))
    · obtain ⟨next,step⟩ := visit_total v utf8 s line rest cut width
      cases next with
      | none => exact .here (nonemptyTest nonempty) step
      | some next =>
        exact .later (nonemptyTest nonempty) step (ih ⟨target,later,invalid⟩
          (Nat.lt_trans (shorterCrlfSuffix line rest) width) next)

#print axioms invalidHeader
end Vva.HttpRejection.HeaderIteration
