import HttpBytePaths
import HttpFraming
import HttpNameStep

namespace Vva.HttpRejection.Framing

/-- Offsets designate the original argument's storage, including for empty
    ranges. Tuples and variants preserve the order of the emitted operands. -/
inductive Data where
  | word (n : Nat) | flag (b : Bool) | view (lo hi : Nat) | peerView (lo hi : Nat) | unit
  | pair (a b : Data) | triple (a b c : Data) | variant (tag : Nat) (v : Data)
  deriving Repr, DecidableEq

def arithmetic (op : String) (a b : Nat) : Option Data :=
  match op with
  | "\"*\"" => if a * b < 2^64 then some (.word (a * b)) else none
  | "\"+\"" => if a + b < 2^64 then some (.word (a + b)) else none
  | "\"-\"" => if b ≤ a then some (.word (a - b)) else none
  | "\"<\"" => some (.flag (decide (a < b)))
  | "\"<=\"" => some (.flag (decide (a ≤ b)))
  | "\">\"" => some (.flag (decide (a > b)))
  | "\">=\"" => some (.flag (decide (a ≥ b)))
  | "\"==\"" => some (.flag (a == b))
  | "\"!=\"" => some (.flag (a != b))
  | _ => none

def isWhitespace (n : Nat) : Bool := n == 32 || n == 9

def Value.evalOn (wire peer : Bytes) (parameter : Nat) (index : Nat) : Value → Option Data
  | .bytes => some (.view 0 wire.length)
  | .peer => some (.peerView 0 peer.length)
  | .parameter => some (.word parameter)
  | .index => some (.word index)
  | .lit n => some (.word n)
  | .unit => some .unit
  | .len a => do
    match ← evalOn wire peer parameter index a with
    | .view lo hi | .peerView lo hi => return .word (hi - lo)
    | _ => none
  | .byte a i => do
    let (source, lo, hi) ← match ← evalOn wire peer parameter index a with
      | .view lo hi => some (wire, lo, hi)
      | .peerView lo hi => some (peer, lo, hi)
      | _ => none
    let .word off ← evalOn wire peer parameter index i | none
    guard (off < hi - lo)
    return .word (← source[lo + off]?).toNat
  | .range a i j => do
    let .view lo hi ← evalOn wire peer parameter index a | none
    let .word first ← evalOn wire peer parameter index i | none
    let .word last ← evalOn wire peer parameter index j | none
    guard (first ≤ last && last ≤ hi - lo)
    return .view (lo + first) (lo + last)
  | .whitespace v => do
    let .word n ← evalOn wire peer parameter index v | none
    return .flag (isWhitespace n)
  | .binary op a b => do
    let .word x ← evalOn wire peer parameter index a | none
    let .word y ← evalOn wire peer parameter index b | none
    arithmetic op x y
  | .neg a => do
    let .flag b ← evalOn wire peer parameter index a | none
    return .flag (!b)
  | .pair a b => return .pair (← evalOn wire peer parameter index a) (← evalOn wire peer parameter index b)
  | .triple a b c => do
    return .triple (← evalOn wire peer parameter index a) (← evalOn wire peer parameter index b) (← evalOn wire peer parameter index c)
  | .variant tag v => return .variant tag (← evalOn wire peer parameter index v)

inductive Exit where
  | again (index : Nat)
  | returned (value : Data)
  deriving Repr, DecidableEq

def Path.evalOn (wire peer : Bytes) (parameter : Nat) (index : Nat) : Path → Option Exit
  | .test v yes no => do
    let .flag condition ← v.evalOn wire peer parameter index | none
    if condition then yes.evalOn wire peer parameter index else no.evalOn wire peer parameter index
  | .requireValue v rest => do
    let _ ← v.evalOn wire peer parameter index
    rest.evalOn wire peer parameter index
  | .again v => do
    let .word n ← v.evalOn wire peer parameter index | none
    return .again n
  | .returned v => return .returned (← v.evalOn wire peer parameter index)

abbrev Path.eval (wire : Bytes) (parameter index : Nat) (path : Path) : Option Exit :=
  path.evalOn wire [] parameter index

/-- Each transition is one complete traversal from the loop head, including
    bounds/overflow checks. A return witness is a finite execution. -/
inductive Runs (path : Path) (wire peer : Bytes) (parameter : Nat) (result : Data) : Nat → Prop
  | done {i} (step : path.evalOn wire peer parameter i = some (.returned result)) :
      Runs path wire peer parameter result i
  | next {i j} (step : path.evalOn wire peer parameter i = some (.again j))
      (tail : Runs path wire peer parameter result j) : Runs path wire peer parameter result i

abbrev Returns (path : Path) (wire : Bytes) (parameter : Nat) (result : Data) :=
  Runs path wire [] parameter result

private theorem getHere {xs : Bytes} (i : Nat) (h : xs[i]? = some b) :
    i < xs.length := (List.getElem?_eq_some_iff.mp h).1

set_option maxRecDepth 8000 in
theorem delimiter_at (hit : wire[i]? = some d) (width : wire.length < 2^64) :
    delimiterPath.eval wire d.toNat i = some (.returned
      (.triple (.view 0 i) (.view (i + 1) wire.length) (.word 1))) := by
  have lt := getHere i hit
  have h : i + 1 ≤ wire.length := lt
  have fits : i + 1 < 2^64 := by omega
  simp [delimiterPath, Path.eval, Path.evalOn, Value.evalOn, arithmetic, exhausted, size, here, succ, prefixView,
    suffixView, hit, lt, fits, h, Nat.le_of_lt lt, guard]

set_option maxRecDepth 8000 in
theorem delimiter_advance (hit : wire[i]? = some b) (different : b ≠ d)
    (width : wire.length < 2^64) : delimiterPath.eval wire d.toNat i = some (.again (i + 1)) := by
  have lt := getHere i hit
  have fits : i + 1 < 2^64 := by omega
  have diff : b.toNat ≠ d.toNat := fun h => different (UInt8.toNat_inj.mp h)
  simp [delimiterPath, Path.eval, Path.evalOn, Value.evalOn, arithmetic, exhausted, size, here, succ, prefixView,
    suffixView, hit, lt, fits, diff, guard]

theorem delimiter_end (wire : Bytes) (d : UInt8) :
    delimiterPath.eval wire d.toNat wire.length = some (.returned
      (.triple (.view 0 wire.length) (.view 0 0) (.word 0))) := by
  simp [delimiterPath, Path.eval, Path.evalOn, Value.evalOn, arithmetic, exhausted, size, guard]


/-- All offsets before the first delimiter take the normal backedge. -/
theorem delimiter_first (pre post : Bytes) (d : UInt8) (absent : d ∉ pre)
    (width : (pre ++ d :: post).length < 2^64) :
    Returns delimiterPath (pre ++ d :: post) d.toNat
      (.triple (.view 0 pre.length) (.view (pre.length + 1) (pre ++ d :: post).length) (.word 1)) 0 := by
  let wire := pre ++ d :: post
  let result := Data.triple (.view 0 pre.length) (.view (pre.length + 1) wire.length) (.word 1)
  have hit : wire[pre.length]? = some d := by simp [wire, List.getElem?_append_right]
  let rec fromIndex (i : Nat) (limit : i ≤ pre.length) : Returns delimiterPath wire d.toNat result i := by
    by_cases atEnd : i = pre.length
    · subst i
      exact .done (delimiter_at hit width)
    · have inside : i < pre.length := by omega
      have value : wire[i]? = some pre[i] := by
        simp [wire, List.getElem?_append_left inside, inside]
      have different : pre[i] ≠ d := fun eq => absent (eq ▸ List.getElem_mem (l := pre) inside)
      exact .next (delimiter_advance value different width) (fromIndex (i + 1) (by omega))
  termination_by pre.length - i
  exact fromIndex 0 (Nat.zero_le _)

private def error400 := Data.variant 1 (.word 400)

private def lineResult (wire : Bytes) (i : Nat) : Option (Bytes × Bytes) → Data
  | none => error400
  | some (line, _) =>
    .variant 0 (.pair (.view 0 (i + line.length)) (.view (i + line.length + 2) wire.length))

private theorem crlf_end (wire : Bytes) :
    crlfPath.eval wire 0 wire.length = some (.returned error400) := by
  simp [crlfPath, Path.eval, Path.evalOn, Value.evalOn, arithmetic, exhausted, size, error400]

private theorem crlf_lf (lf : wire[i]? = some 10) :
    crlfPath.eval wire 0 i = some (.returned error400) := by
  have lt := getHere i lf
  simp [crlfPath, Path.eval, Path.evalOn, Value.evalOn, arithmetic, exhausted, size, here, lf, lt, error400, guard]

private theorem crlf_advance (hit : wire[i]? = some b) (notCr : b ≠ 13) (notLf : b ≠ 10)
    (width : wire.length < 2^64) : crlfPath.eval wire 0 i = some (.again (i + 1)) := by
  have lt := getHere i hit
  have fits : i + 1 < 2^64 := by omega
  have hc : b.toNat ≠ 13 := fun h => notCr (UInt8.toNat_inj.mp h)
  have hl : b.toNat ≠ 10 := fun h => notLf (UInt8.toNat_inj.mp h)
  simp [crlfPath, Path.eval, Path.evalOn, Value.evalOn, arithmetic, exhausted, size, here, succ,
    hit, lt, fits, hc, hl, guard]

private theorem crlf_cr (cr : wire[i]? = some 13) (width : wire.length < 2^64) :
    crlfPath.eval wire 0 i = some (.returned
      (if wire[i+1]? = some 10 then
        .variant 0 (.pair (.view 0 i) (.view (i+2) wire.length)) else error400)) := by
  have lt := getHere i cr
  have fits : i + 1 < 2^64 := by omega
  by_cases next : i + 1 < wire.length
  · have atNext : wire[i + 1]? = some wire[i + 1] := List.getElem?_eq_getElem next
    have fits' : i + 1 + 1 < 2^64 := by omega
    have upper : i + 1 + 1 ≤ wire.length := by omega
    have nr : ¬ i + 1 ≥ wire.length := by omega
    by_cases lf : wire[i+1] = 10
    · simp [crlfPath, Path.eval, Path.evalOn, Value.evalOn, arithmetic, exhausted, size, here, succ,
        cr, lt, fits, next, atNext, fits', upper, nr, lf, prefixView, suffixView,
        Nat.le_of_lt lt, error400, guard]
    · have other : wire[i+1].toNat ≠ 10 := fun h => lf (UInt8.toNat_inj.mp h)
      simp [crlfPath, Path.eval, Path.evalOn, Value.evalOn, arithmetic, exhausted, size, here, succ,
        cr, lt, fits, next, atNext, nr, lf, other, error400, guard]
  · have ge : i + 1 ≥ wire.length := by omega
    have out : wire[i + 1]? = none := List.getElem?_eq_none ge
    simp [crlfPath, Path.eval, Path.evalOn, Value.evalOn, arithmetic, exhausted, size, here, succ,
      cr, lt, fits, ge, out, error400, guard]

/-- Replaying the actual framing path returns a finite result on every
    representable suffix. A successful pair carries offsets into the one
    original argument. A bare CR or LF takes the error branch. -/
theorem strictLine (wire : Bytes) (width : wire.length < 2^64) :
    Returns crlfPath wire 0 (lineResult wire 0 (checkedLine wire)) 0 := by
  suffices scan : ∀ (tail : Bytes) (i : Nat), i ≤ wire.length → wire.drop i = tail →
      Returns crlfPath wire 0 (lineResult wire i (checkedLine tail)) i from
    scan wire 0 (Nat.zero_le _) (by simp)
  intro tail
  induction tail with
  | nil =>
    intro i bound suffix
    have len := congrArg List.length suffix
    simp at len
    have eq : i = wire.length := by omega
    subst i
    exact .done (crlf_end wire)
  | cons b tail ih =>
    intro i bound suffix
    have hit : wire[i]? = some b := by
      have atZero := congrArg (fun l : Bytes => l[0]?) suffix
      simpa [List.getElem?_drop] using atZero
    have next : wire[i+1]? = tail.head? := by
      have atOne := congrArg (fun l : Bytes => l[1]?) suffix
      simpa [List.getElem?_drop, List.head?_eq_getElem?] using atOne
    by_cases lf : b = 10
    · subst b
      exact .done (by simpa [checkedLine, lineResult] using crlf_lf hit)
    by_cases cr : b = 13
    · subst b
      apply Runs.done
      by_cases complete : tail.head? = some 10 <;>
        simpa [next, complete, checkedLine, lineResult] using crlf_cr hit width
    · have shorter : wire.drop (i+1) = tail := by
        rw [← List.drop_drop, suffix]
        rfl
      have reached := ih (i + 1) (getHere i hit) shorter
      apply Runs.next (crlf_advance hit cr lf width)
      cases checked : checkedLine tail with
      | none => simpa [checkedLine, checked, lf, cr, lineResult] using reached
      | some pair =>
        obtain ⟨line, rest⟩ := pair
        simpa [checkedLine, checked, lf, cr, lineResult, Nat.add_assoc, Nat.add_comm,
          Nat.add_left_comm] using reached


/-- Exhausting a field with no colon returns the input and the empty range
    at its beginning. The false field is part of the returned tuple. -/
theorem delimiter_missing (wire : Bytes) (d : UInt8) (absent : d ∉ wire)
    (width : wire.length < 2^64) :
    Returns delimiterPath wire d.toNat (.triple (.view 0 wire.length) (.view 0 0) (.word 0)) 0 := by
  let result := Data.triple (.view 0 wire.length) (.view 0 0) (.word 0)
  let rec scan (i : Nat) (limit : i ≤ wire.length) : Returns delimiterPath wire d.toNat result i := by
    by_cases atEnd : i = wire.length
    · subst i
      exact .done (delimiter_end wire d)
    · have inside : i < wire.length := by omega
      have hit := List.getElem?_eq_getElem inside
      have different : wire[i] ≠ d := fun eq => absent (eq ▸ List.getElem_mem (l := wire) inside)
      exact .next (delimiter_advance hit different width) (scan (i + 1) inside)
  termination_by wire.length - i
  exact scan 0 (Nat.zero_le _)

theorem framedLine (line rest : Bytes) (frame : NoCrlf line)
    (width : (line ++ crlf ++ rest).length < 2^64) :
    Returns crlfPath (line ++ crlf ++ rest) 0
      (if 13 ∈ line ∨ 10 ∈ line then .variant 1 (.word 400)
       else .variant 0 (.pair (.view 0 line.length)
         (.view (line.length + 2) (line ++ crlf ++ rest).length))) 0 := by
  have path := strictLine (line ++ crlf ++ rest) width
  rw [checkedLine_first line rest frame] at path
  split <;> rename_i h <;> simpa [h, lineResult, error400] using path

/-- Read the indicated half-open view relative to its live shared argument. -/
def viewBytes (wire : Bytes) (lo hi : Nat) := (wire.drop lo).take (hi - lo)

theorem wireCut (pre separator post : Bytes) :
    let wire := pre ++ separator ++ post
    viewBytes wire 0 pre.length = pre ∧
    viewBytes wire (pre.length + separator.length) wire.length = post := by
  simp [viewBytes, List.append_assoc, ← Nat.add_assoc, Nat.add_sub_cancel_left]

/-- A complete sequence of name iterations ending at a rejected byte.
    Each true reply from the selected callee advances the machine-width
    index by one on the same view. -/
inductive RejectsName (classify : UInt8 → Option Bool) (name : Bytes) : Nat → Prop where
  | bad {i b} (read : name[i]? = some b) (answer : classify b = some false)
      (branch : nameStep name i = some .reject400) : RejectsName classify name i
  | pass {i b} (read : name[i]? = some b) (answer : classify b = some true)
      (branch : nameStep name i = some (.advance (i + 1)))
      (fits : (BitVec.ofNat 64 i + 1#64).toNat = i + 1)
      (later : RejectsName classify name (i + 1)) : RejectsName classify name i

private theorem scanBad {position : Nat} (classifierLaw : ∀ b, classify b = some (token b))
    (bad : name[position]? = some byte) (invalid : token byte = false)
    (width : name.length < 2^64) : RejectsName classify name 0 := by
  let rec scan (i : Nat) (atOrBefore : i ≤ position) : RejectsName classify name i := by
    have inside : i < name.length := Nat.lt_of_le_of_lt atOrBefore (getHere position bad)
    let b := name[i]
    have hit : name[i]? = some b := List.getElem?_eq_getElem inside
    cases choice : token b with
    | false =>
      exact .bad hit (by simpa [choice] using classifierLaw b) (nameStep_reject hit choice)
    | true =>
      have ne : i ≠ position := by
        intro same
        have atBad : name[i]? = some byte := by simpa [same] using bad
        have eq := Option.some.inj (hit.symm.trans atBad)
        simp [eq, invalid] at choice
      have before : i < position := by omega
      obtain ⟨branch, fits, _⟩ := nameStep_advance hit choice width
      exact .pass hit (by simpa [choice] using classifierLaw b) branch fits (scan (i + 1) before)
  termination_by position - i
  exact scan 0 (Nat.zero_le _)

/-- Two ways a framed bad field reaches 400 in the helper/scan model.
    The successful line and delimiter cuts identify the exact byte views
    on which the following steps operate. -/
inductive BadFieldTrace (linePath splitPath : Path) (classify : UInt8 → Option Bool)
    (field rest : Bytes) : Prop where
  | early (framing : Returns linePath (field ++ crlf ++ rest) 0 (.variant 1 (.word 400)) 0)
  | rejected (name value : Bytes)
      (framing : Returns linePath (field ++ crlf ++ rest) 0
        (.variant 0 (.pair (.view 0 field.length)
          (.view (field.length + 2) (field ++ crlf ++ rest).length))) 0)
      (fieldBytes : viewBytes (field ++ crlf ++ rest) 0 field.length = field)
      (restBytes : viewBytes (field ++ crlf ++ rest) (field.length + 2)
        (field ++ crlf ++ rest).length = rest)
      (split : Returns splitPath field 58
        (.triple (.view 0 name.length) (.view (name.length + 1) field.length) (.word 1)) 0)
      (nameBytes : viewBytes field 0 name.length = name)
      (valueBytes : viewBytes field (name.length + 1) field.length = value)
      (scan : RejectsName classify name 0)

theorem rejectedField (frame : NoCrlf field) (invalid : BadField field)
    (width : (field ++ crlf ++ rest).length < 2^64)
    (classifierLaw : ∀ b, classify b = some (token b)) :
    BadFieldTrace crlfPath delimiterPath classify field rest := by
  have framing := framedLine field rest frame width
  by_cases bare : 13 ∈ field ∨ 10 ∈ field
  · exact .early (by simpa [bare] using framing)
  · rw [if_neg bare] at framing
    obtain ⟨name, value, layout, absent, i, b, read, bad⟩ := invalid
    have colon : field = name ++ 58 :: value := by simpa using layout
    have fwidth : field.length < 2^64 := by simp at width; omega
    have nwidth : name.length < 2^64 := by rw [colon] at fwidth; simp at fwidth; omega
    have cuts := wireCut field crlf rest
    have parts := wireCut name [58] value
    apply BadFieldTrace.rejected name value framing cuts.1
    · exact cuts.2
    · rw [colon]
      exact delimiter_first name value 58 absent (colon ▸ fwidth)
    · rw [layout]
      exact parts.1
    · rw [layout]
      exact parts.2
    · exact scanBad classifierLaw read bad nwidth

#print axioms rejectedField

#print axioms delimiter_first
#print axioms delimiter_missing
#print axioms framedLine
#print axioms wireCut

end Vva.HttpRejection.Framing
