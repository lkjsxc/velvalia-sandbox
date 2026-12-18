namespace Vva.HttpRejection

abbrev Bytes := List UInt8

def token (byte : UInt8) : Bool :=
  let n := byte.toNat
  (65 ≤ n && n ≤ 90) || (97 ≤ n && n ≤ 122) || (48 ≤ n && n ≤ 57) ||
    [33, 35, 36, 37, 38, 39, 42, 43, 45, 46, 94, 95, 96, 124, 126].contains n

def crlf : Bytes := [13, 10]

def NoCrlf (line : Bytes) : Prop :=
  ∀ pre suffix : Bytes, line ≠ pre ++ crlf ++ suffix

def SupportedLine (line : Bytes) : Prop :=
  ∃ method target version : Bytes,
    line = method ++ [32] ++ target ++ [32] ++ version ∧
    method ≠ [] ∧ method.all token = true ∧
    target ≠ [] ∧ target.all (fun byte => 32 < byte.toNat && byte.toNat < 127) = true ∧
    (version = [72, 84, 84, 80, 47, 49, 46, 48] ∨
     version = [72, 84, 84, 80, 47, 49, 46, 49])

/-- The witness position is in the nonempty byte prefix before the first colon. -/
def BadField (field : Bytes) : Prop :=
  ∃ name value : Bytes, field = name ++ [58] ++ value ∧ 58 ∉ name ∧
    ∃ (index : Nat) (byte : UInt8), name[index]? = some byte ∧ token byte = false

/-- The list comes from the wire bytes, up to the first empty line. -/
inductive HeaderBytes : Bytes → List Bytes → Prop where
  | last (body : Bytes) : HeaderBytes (crlf ++ body) []
  | field {line rest fields} (nonempty : line ≠ []) (undelimited : NoCrlf line)
      (tail : HeaderBytes rest fields) : HeaderBytes (line ++ crlf ++ rest) (line :: fields)

/-- Each completed name-loop iteration is a terminating transition. The byte
    argument denotes the current element on the original, still-live name view. -/
structure NameCut (State : Bytes → Type) where
  rejects : {remaining : Bytes} → State remaining → Prop
  invalid : ∀ byte rest (state : State (byte :: rest)), token byte = false → rejects state
  advance : ∀ byte rest (state : State (byte :: rest)), token byte = true →
    ∃ next : State rest, rejects next → rejects state

theorem NameCut.invalidAt {State : Bytes → Type} (cut : NameCut State) {name : Bytes}
    {position : Nat} {byte : UInt8} (atByte : name[position]? = some byte)
    (bad : token byte = false) (state : State name) : cut.rejects state := by
  induction name generalizing position with
  | nil => simp at atByte
  | cons first rest ih =>
    cases test : token first with
    | false => exact cut.invalid first rest state test
    | true =>
      cases position with
      | zero =>
        simp at atByte
        simp_all
      | succ position =>
        obtain ⟨next, resume⟩ := cut.advance first rest state test
        exact resume (ih (by simpa using atByte) next)

/-- Proof interface for an actual parser cut at a header loop head. A resume
    must describe the terminating prefix to the next head on precisely `rest`.
    Return of 400 denotes the entry's real error variant and payload. -/
structure FieldCut (State : Bytes → Type) where
  rejects400 : {wire : Bytes} → State wire → Prop
  resume : {wire rest : Bytes} → State wire → State rest → Prop
  compose : ∀ {wire rest} (state : State wire) (next : State rest),
    resume state next → rejects400 next → rejects400 state
  progress : ∀ line rest (state : State (line ++ crlf ++ rest)), line ≠ [] → NoCrlf line →
    rejects400 state ∨ ∃ next : State rest, resume state next
  rejectBad : ∀ line rest (state : State (line ++ crlf ++ rest)), line ≠ [] →
    NoCrlf line → BadField line → rejects400 state

/-- Review the first-colon split separately from the name scan. The prefix
    across the split may itself return 400 (for example an invalid field line). -/
theorem rejectFieldFromName {FieldState NameState : Bytes → Type} (cut : NameCut NameState)
    (rejects400 : {wire : Bytes} → FieldState wire → Prop)
    (splitName : ∀ name value rest (state : FieldState ((name ++ [58] ++ value) ++ crlf ++ rest)),
      58 ∉ name → rejects400 state ∨ ∃ split : NameState name, cut.rejects split → rejects400 state)
    (bad : BadField line) (state : FieldState (line ++ crlf ++ rest)) : rejects400 state := by
  obtain ⟨name, value, rfl, noColon, index, byte, atByte, invalid⟩ := bad
  rcases splitName name value rest state noColon with already | ⟨split, fromName⟩
  · exact already
  · exact fromName (cut.invalidAt atByte invalid split)

theorem FieldCut.invalidField {State : Bytes → Type} (cut : FieldCut State)
    (framing : HeaderBytes wire fields) (bad : ∃ line ∈ fields, BadField line)
    (state : State wire) : cut.rejects400 state := by
  induction framing with
  | last => simp at bad
  | @field line rest fields nonempty undelimited tail ih =>
    obtain ⟨badLine, member, invalid⟩ := bad
    rcases List.mem_cons.mp member with rfl | later
    · exact cut.rejectBad _ _ state nonempty undelimited invalid
    · rcases cut.progress line rest state nonempty undelimited with already | ⟨next, goes⟩
      · exact already
      · exact cut.compose state next goes (ih ⟨badLine, later, invalid⟩ next)

/-- Prefix evidence covers the request line and the allowlist for every
    methods string. The wire equality is independent of parser control flow. -/
structure RequestCut (State : Bytes → Type) where
  fields : FieldCut State
  rejects400 : Bytes → String → Prop
  requestLine : ∀ line headers methods, SupportedLine line →
    rejects400 (line ++ crlf ++ headers) methods ∨
    ∃ state : State headers, fields.rejects400 state → rejects400 (line ++ crlf ++ headers) methods

theorem RequestCut.invalidHeader {State : Bytes → Type} (cut : RequestCut State) (methods : String)
    {headerLines : List Bytes}
    (wireBytes : wire = line ++ crlf ++ headers) (supported : SupportedLine line)
    (framing : HeaderBytes headers headerLines) (bad : ∃ field ∈ headerLines, BadField field) :
    cut.rejects400 wire methods := by
  rw [wireBytes]
  rcases cut.requestLine line headers methods supported with already | ⟨state, atHeaders⟩
  · exact already
  · exact atHeaders (cut.fields.invalidField framing bad state)

#print axioms NameCut.invalidAt
#print axioms rejectFieldFromName
#print axioms RequestCut.invalidHeader

end Vva.HttpRejection
