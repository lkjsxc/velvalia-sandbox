import SealedOwners

/-! A second pass over already typed, admitted ordinary operations. This
    small text reader is for two-unit controls, not the production decoder.
    Unsupported syntax has a distinct result from an authority refusal. -/
namespace Vva.Sealed.Raw

inductive Fault
  | malformed
  | forbidden (op : Access)
  deriving DecidableEq, Repr

abbrev Result := Except Fault
private def need (x : Option α) : Result α := match x with | some a => .ok a | none => .error .malformed
private def expect (p : Bool) : Result Unit := if p then pure () else throw .malformed
private def number (s : String) := need (Input.decimal s.toList)

structure Nominal where
  owner : Principal
  key : String
  deriving DecidableEq, Repr

structure Decl where
  origin : Nominal
  privateFields : List Nat

/-- Two separate envelopes: principal comes from admission of the definitions,
    while the untrusted seal row can only refer back to this very unit. -/
def ownerDecl (principal : Principal) : List String → Result Decl
  | ["type \"even::Even\" struct move \"value\" 3", "seal 7 self \"Even\""] =>
      pure ⟨⟨principal, "Even"⟩, [3]⟩
  | _ => throw .malformed

inductive Ty
  | scalar
  | ref (pointee : Nat)
  | record (owner : Option Nominal) (fields : List Nat)
  | opaque (owner : Nominal)
  | sum (owner : Nominal) (alternatives : Nat)

abbrev Types := Nat → Option Ty

/-- Slot 0 is an authenticated dependency edge. The candidate has no way
    to mark that local slot self or insert a different representation. -/
def imported (deps : List Nominal) : List String → Result Ty
  | ["type \"even::Even\" opaque move", "seal 7 import 0 \"Even\""] => do
    let n ← need deps[0]?
    expect (n.key == "Even")
    return .opaque n
  | _ => throw .malformed

private def allow (who : Principal) (n : Nominal) (a : Access) : Result Unit :=
  if permits who n.owner a then pure () else throw (.forbidden a)

private def members (who : Principal) (a : Access) : Ty → Result (List Nat)
  | .record none fs => pure fs
  | .record (some n) fs => do allow who n a; pure fs
  | .opaque n => do allow who n a; throw .malformed
  | _ => throw .malformed

theorem foreignMember (foreign : who ≠ n.owner) (op : Access) (fs : List Nat) :
    members who op (.record (some n) fs) = .error (.forbidden op) ∧
    members who op (.opaque n) = .error (.forbidden op) := by
  simp [members, allow, permits, foreign, throw, bind, Except.bind, Except.instMonad]

private def path (who : Principal) (types : Types) (ty : Nat) : List String → Result Nat
  | [] => pure ty
  | "deref" :: rest => do
    let .ref pointee ← need (types ty) | throw .malformed
    path who types pointee rest
  | "field" :: idx :: rest => do
    let fs ← members who .project (← need (types ty))
    let next ← need fs[← number idx]?
    path who types next rest
  | _ => throw .malformed

private def slotType (locals : List Nat) (token : String) : Result Nat := do
  need locals[← number token]?

private def row (who : Principal) (ts : Types) (ls : List Nat) (text : String) : Result Unit := do
  match ← need (Bundle.opWords text) with
  | ["int",d,n] => expect ((← slotType ls d) == 3); let _ ← number n; pure ()
  | "struct" :: d :: args =>
    let fields ← members who .construct (← need (ts (← slotType ls d)))
    expect (fields == (← args.mapM (slotType ls)))
  | "read" :: d :: mode :: src :: segments =>
    expect (mode == "copy" || mode == "move")
    expect ((← slotType ls d) == (← path who ts (← slotType ls src) segments))
  | ["tag-test",d,s,k] =>
    expect ((← slotType ls d) == 1)
    match ← need (ts (← slotType ls s)) with
    | .sum n count => allow who n .matchTag; expect ((← number k) < count)
    | .opaque n => do allow who n .matchTag; throw .malformed
    | _ => throw .malformed
  | ["return",s] => let _ ← slotType ls s; pure ()
  | ["drop",s] => let _ ← slotType ls s; pure ()
  | _ => throw .malformed

/-- The baseline checker handles ordinary ownership and local liveness.
    Decode the whole selected function; a malformed body cannot pass. -/
def accessBody (who : Principal) (ts : Types) (body : List String) : Result Unit := do
  let header :: tail := body | throw .malformed
  let ["fn",_,params,result] := Input.words header | throw .malformed
  let (ls,rest) := tail.span (fun l => (Bundle.localType l).isSome)
  let locals ← need (ls.mapM Bundle.localType)
  expect ((← number params) ≤ locals.length)
  let "endfn" :: ret :: rev := rest.reverse | throw .malformed
  let ["return",v] ← need (Bundle.opWords ret) | throw .malformed
  expect ((← slotType locals v) == (← number result))
  rev.reverse.forM (row who ts locals)
  row who ts locals ret

def types (even : Ty) : Types
  | 1 | 3 => some .scalar
  | 7 => some even
  | 8 => some (.ref 7)
  | 9 => some (.record none [7])
  | _ => none

def ownerRows := ["type \"even::Even\" struct move \"value\" 3", "seal 7 self \"Even\""]
def appRows := ["type \"even::Even\" opaque move", "seal 7 import 0 \"Even\""]

/-- The constructor and constant are the discriminating instructions of P3.
    This two-unit client returns the proposed sealed value directly. -/
def p3 := ["fn \"forge\" 0 7", "local \"$\" 3 let", "local \"e\" 7 let",
  "@12:22 int 0 85", "@12:11 struct 1 0", "@12:5 return 1", "endfn"]

def project := ["fn \"peek\" 1 3", "local \"e\" 8 let", "local \"w\" 3 let",
  "@9:37 read 1 copy 0 deref field 0", "@9:9 drop 0", "@9:9 return 1", "endfn"]

def nested := ["fn \"nested\" 1 3", "local \"outer\" 9 let", "local \"w\" 3 let",
  "@2:8 read 1 copy 0 field 0 field 0", "@2:1 drop 0", "@2:1 return 1", "endfn"]

def matchBody := ["fn \"match_private\" 1 1", "local \"e\" 7 let", "local \"test\" 1 let",
  "@2:5 tag-test 1 0 0", "@2:1 drop 0", "@2:1 return 1", "endfn"]

def pass := ["fn \"pass\" 1 7", "local \"e\" 7 let", "local \"$\" 7 let",
  "@2:5 read 1 move 0", "@2:1 return 1", "endfn"]

def owner : Principal := ⟨1,1⟩
def consumer : Principal := ⟨1,2⟩

def twoUnits (sealedType clientBody : List String) : Result Unit := do
  let d ← ownerDecl owner ownerRows
  let ty ← imported [d.origin] sealedType
  accessBody consumer (types ty) clientBody

def inOwner (body : List String) : Result Unit := do
  let d ← ownerDecl owner ownerRows
  accessBody owner (types (.record (some d.origin) d.privateFields)) body

/-- Private versus opaque metadata by itself is insufficient: even if the
    concrete type is visible to the linker, the dependent principal refuses. -/
theorem controls :
    twoUnits appRows p3 = .error (.forbidden .construct) ∧
    twoUnits appRows project = .error (.forbidden .project) ∧
    twoUnits appRows nested = .error (.forbidden .project) ∧
    accessBody consumer (types (.sum ⟨owner,"PrivateEnum"⟩ 2)) matchBody =
      .error (.forbidden .matchTag) ∧
    accessBody owner (types (.sum ⟨owner,"PrivateEnum"⟩ 2)) matchBody = .ok () ∧
    twoUnits appRows pass = .ok () ∧
    inOwner p3 = .ok () ∧ inOwner project = .ok () ∧
    twoUnits ownerRows p3 = .error .malformed ∧
    accessBody consumer (types (.record (some ⟨owner,"Even"⟩) [3])) p3 =
      .error (.forbidden .construct) := by repeat constructor

#print axioms foreignMember
#print axioms controls
end Vva.Sealed.Raw
