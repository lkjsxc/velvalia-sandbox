import Native

namespace Vva.Input

/-- Structural tokenization and decimal conversion reduce inside the kernel. -/
def splitChar (sep : Char) (input : String) : List String :=
  go input.toList [] []
where
  go : List Char → List Char → List String → List String
    | [], token, acc => (String.mk token.reverse :: acc).reverse
    | c :: cs, token, acc =>
      if c = sep then go cs [] (String.mk token.reverse :: acc)
      else go cs (c :: token) acc

def decimal (cs : List Char) : Option Nat := do
  guard (!cs.isEmpty)
  cs.foldlM (fun n c => do
    guard ('0'.toNat ≤ c.toNat && c.toNat ≤ '9'.toNat)
    return n * 10 + (c.toNat - '0'.toNat)) 0

private def signed (s : String) : Option Int :=
  match s.toList with
  | '-' :: cs => (decimal cs).map (fun n => -(Int.ofNat n))
  | cs => (decimal cs).map Int.ofNat

/-- This reads the canonical writer's spelling for the entire selected entry.
    A projection, directive, control edge, non-i64 local or extra return refuses. -/
def slot (n : Nat) (token : String) : Option (Fin n) := do
  let i ← decimal token.toList
  if h : i < n then some ⟨i, h⟩ else none

def words (line : String) : List String := splitChar ' ' line

def location (s : String) : Bool :=
  match s.toList with
  | '@' :: cs =>
    match splitChar ':' (String.mk cs) with
    | [line, col] => (decimal line.toList).getD 0 > 0 && (decimal col.toList).getD 0 > 0
    | _ => false
  | _ => false

def instruction (n : Nat) (line : String) : Option (Instr n) := do
  let loc :: args := words line | none
  guard (location loc)
  match args with
  | ["int", d, imm] =>
    let i ← signed imm
    guard (-(2^63 : Int) ≤ i && i < (2^63 : Int))
    return .lit (← slot n d) (BitVec.ofInt 64 i)
  | ["read", d, "copy", s] => return .copy (← slot n d) (← slot n s)
  | ["read", d, "move", s] => return .transfer (← slot n d) (← slot n s)
  | ["assign", s, d] => return .assign (← slot n s) (← slot n d)
  | ["drop", s] => return .drop (← slot n s)
  | ["binary", d, op, a, b] =>
    let fn : Bin ← match op with
      | "\"^\"" => some .xor
      | "\"&\"" => some .and
      | "\"|\"" => some .or
      | _ => none
    return .binary (← slot n d) fn (← slot n a) (← slot n b)
  | _ => none

private def localDecl (line : String) : Bool :=
  match words line with
  | ["local", name, "3", "let"] =>
    match name.toList with
    | '"' :: tail => tail.getLast? == some '"' && tail.dropLast.all (fun c => c.isAlphanum || c = '_' || c = '$')
    | _ => false
  | _ => false

def parseEntry (text : String) : Option ((n : Nat) × Body n) := do
  let "fn \"probe\" 0 3" :: lines := splitChar '\n' text | none
  let (locals, body) := lines.span localDecl
  let "endfn" :: ret :: revCode := body.reverse | none
  let [loc, "return", i] := words ret | none
  guard (location loc)
  let r ← slot locals.length i
  let code ← revCode.reverse.mapM (instruction locals.length)
  return ⟨locals.length, ⟨code, r⟩⟩

def acceptedText (text : String) : Bool :=
  match parseEntry text with
  | some ⟨_, p⟩ => admit p
  | none => false

def validatesText (text : String) (bytes : List X86.Byte) : Bool :=
  match parseEntry text with
  | some ⟨_, p⟩ => X86.validate p bytes
  | none => false

theorem checked_text_refines (text : String) (bytes : List X86.Byte)
    (h : validatesText text bytes = true) :
    ∃ (n : Nat) (p : Body n) (ops : List X86.Op) (w : Word), parseEntry text = some ⟨n, p⟩ ∧
      X86.decode bytes = some ops ∧ admit p = true ∧ denote p = some w ∧
      ∀ incoming : X86.Regs Word, ops.foldl X86.machine incoming .ax = w := by
  unfold validatesText at h
  cases hs : parseEntry text with
  | none => simp [hs] at h
  | some pair =>
    obtain ⟨n, p⟩ := pair
    simp only [hs] at h
    obtain ⟨ops, w, hd, ha, hw, hm⟩ := X86.return_refinement _ _ h
    exact ⟨n, p, ops, w, rfl, hd, ha, hw, hm⟩

end Vva.Input
