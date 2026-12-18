import Lending
import Bundle

namespace Vva.Lending
open Calls Input

private def component (types : List String) (i : Nat) (kind : String) (permission : String := "shared") : Option Nat := do
  let row ← types[i]?
  let [k, access, target] ← Bundle.typeWords row | none
  guard (k == kind && access == permission)
  let t ← decimal target.toList
  guard (t < types.length)
  return t

private def op (types locals : List String) (line : String) : Option (Op locals.length) := do
  let ix := slot locals.length
  let ty := fun (i : Fin locals.length) => Bundle.localType locals[i]
  match ← Bundle.opWords line with
  | ["read", dst, mode, src] =>
    let d ← ix dst
    let a ← ix src
    guard (ty d == ty a)
    match mode with
    | "copy" => return .copy d a
    | "move" => return .move d a
    | _ => none
  | ["assign", src, dst] =>
    let d ← ix dst
    let a ← ix src
    guard (ty d == ty a)
    return .assign a d
  | ["int", dst, imm] =>
    let d ← ix dst
    guard (ty d == some 4)
    let k ← decimal imm.toList
    guard (k < 2^63)
    return .index d k
  | ["borrow", dst, "shared", src, "deref", "index", idx] =>
    let d ← ix dst
    let a ← ix src
    let k ← ix idx
    let seq ← component types (← ty a) "ref"
    let element ← component types seq "slice"
    guard (ty k == some 4 && component types (← ty d) "ref" == some element)
    return .child d a k
  | ["drop", src] => return .drop (← ix src)
  | _ => none

structure Signature where
  params : List Nat
  result : Nat

def linearOp : Op n → Bool
  | .move .. | .assign .. | .drop .. => true
  | _ => false

def moveOnly (p : Body) : Bool := p.code.all linearOp

private def formalTypes (access : Permission) (types : List String) (params : List Nat)
    (rty : Nat) (mode : Mode) (source : Nat) : Bool :=
  match params with
  | [a, b] =>
    (component types a "ref").isSome &&
    match access with
    | .shared => (component types b "ref").isSome && (component types rty "ref").isSome
    | .exclusive => (component types b "ref" "mut").isSome && b == rty && mode == .exact && source == 1
  | _ => false


private def parseBody (access : Permission) (types block : List String) : Option (Signature × Body) := do
  let header :: leaf :: body := block | none
  let ["fn", _, "2", ret] := words header | none
  let rty ← decimal ret.toList
  let ["return-leaf", "0", kind, input] := words leaf | none
  let mode ← match kind with
    | "exact" => some Mode.exact
    | "bound" => some Mode.bound
    | _ => none
  let source ← decimal input.toList
  guard (source < 2)
  let (locals, code) := body.span (fun s => (Bundle.localType s).isSome)
  let localTypes ← locals.mapM Bundle.localType
  let params := localTypes.take 2
  guard (formalTypes access types params rty mode source)
  guard (localTypes.all (fun t => t == 4 || (component types t "ref").isSome ||
    (access == .exclusive && (component types t "ref" "mut").isSome)))
  let ret :: earlier := code.reverse | none
  let ["return", reg] ← Bundle.opWords ret | none
  let r ← slot locals.length reg
  guard (Bundle.localType locals[r] == some rty)
  let instructions ← earlier.reverse.mapM (op types locals)
  guard (access == .shared || instructions.all linearOp)
  return (⟨params, rty⟩, ⟨2, locals.length, instructions,
    r, ⟨mode,source⟩⟩)

structure Site where
  n : Nat
  first : Fin n
  second : Fin n
  dst : Fin n
  callee : Nat
  body : Body

private structure CallRow where
  size : Nat
  first : Fin size
  second : Fin size
  dst : Fin size
  callee : Nat
  params : List Nat
  result : Nat

private def callRow (locals : List String) (line : String) : Option CallRow := do
  let ["call", dst, fid, a, b] ← Bundle.opWords line | none
  let d ← slot locals.length dst
  let x ← slot locals.length a
  let y ← slot locals.length b
  let tx ← Bundle.localType locals[x]
  let ty ← Bundle.localType locals[y]
  let td ← Bundle.localType locals[d]
  return ⟨_, x, y, d, ← decimal fid.toList, [tx, ty], td⟩

private def callAt (block : List String) (pc : Nat) : Option CallRow := do
  let header :: rows := block | none
  let ["fn", _, _, _] := words header | none
  let rows := match rows with
    | leaf :: xs => if (words leaf).head? == some "return-leaf" then xs else rows
    | [] => []
  let (locals, code) := rows.span (fun s => (Bundle.localType s).isSome)
  callRow locals (← code[pc]?)

/-- pc counts instructions after the caller's locals. The complete callee at
    the file's numeric target is parsed, including the declared return leaf.
    Surrounding caller instructions stay under ordinary whole-file checking. -/
def selectSiteAs (access : Permission) (lines : List String) (caller pc : Nat) : Option Site := do
  let table ← Bundle.parse lines
  let row ← callAt (← table.bodies[caller]?) pc
  let (signature, p) ← parseBody access table.types (← table.bodies[row.callee]?)
  guard (row.params == signature.params && row.result == signature.result)
  return ⟨row.size, row.first, row.second, row.dst, row.callee, p⟩


def selectSite := selectSiteAs .shared

def actuals (a b : Ref) (i : Nat) : Ref := if i = 0 then a else b

/-- Consume descriptors left to right, run the selected callee, then put the
    issued result in the caller's destination. Other occupied locals are opaque. -/
def transfer (s : Site) (pre : Slots s.n Ref) (ends : Storage → Nat) (now deadline : Nat) :
    Option (Slots s.n Ref) := do
  let a ← pre s.first
  let t := setSlot pre s.first none
  let b ← t s.second
  let out ← lend s.body (actuals a b) ends now deadline
  put (setSlot t s.second none) s.dst out

def Follows (mode : Mode) (input out : Ref) (ends : Storage → Nat) (now deadline : Nat) : Prop :=
  ∃ tail, (mode = .exact → tail = []) ∧ out.storage = input.storage ∧
    out.path = input.path ++ tail ∧ out.permission = .shared ∧ out.expires = deadline ∧
    now < deadline ∧ ∀ t, now ≤ t → t < out.expires → t < input.expires ∧ t < ends out.storage

theorem transfer_origin (s : Site) (pre post : Slots s.n Ref) (ends : Storage → Nat)
    (now deadline : Nat) (ok : transfer s pre ends now deadline = some post) :
    ∃ a b out, pre s.first = some a ∧ pre s.second = some b ∧
      post = setSlot (setSlot (setSlot pre s.first none) s.second none) s.dst (some out) ∧
      post s.dst = some out ∧
      Follows s.body.contract.mode (actuals a b s.body.contract.parameter) out ends now deadline := by
  by_cases same : s.second = s.first
  · cases ha : pre s.first <;> simp [transfer, setSlot, same, ha] at ok
  · cases ha : pre s.first with
    | none => simp [transfer, ha] at ok
    | some a =>
      cases hb : pre s.second with
      | none => simp [transfer, ha, setSlot, same, hb] at ok
      | some b =>
        have ht : setSlot pre s.first none s.second = some b := by simp [setSlot, same, hb]
        simp only [transfer, ha, ht] at ok
        dsimp only [Bind.bind, Option.bind] at ok
        cases hv : lend s.body (actuals a b) ends now deadline with
        | none => simp [hv] at ok
        | some out =>
          rw [hv] at ok
          let rest := setSlot (setSlot pre s.first none) s.second none
          change put rest s.dst out = some post at ok
          cases hd : rest s.dst with
          | some _ => simp [put, hd] at ok
          | none =>
            simp [put, hd] at ok
            subst post
            exact ⟨a, b, out, rfl, rfl, rfl, by simp [setSlot], origin_preservation _ _ _ _ _ _ hv⟩

/-- Observable certificate fields are derived from actual opcodes and operand order. -/
def summary (lines : List String) (caller pc : Nat) :
    Option (Nat × Nat × Nat × Nat × Contract × Origin) := do
  let s ← selectSite lines caller pc
  let o ← infer s.body
  guard (fits s.body.contract o)
  return (s.callee, s.first.val, s.second.val, s.dst.val, s.body.contract, o)

/-- Successful file reduction links the actual call operands and body to the
    concrete result for every input satisfying the shared lifetime premises. -/
theorem file_lending (lines : List String) (caller pc target first second dst : Nat)
    (c : Contract) (o : Origin)
    (ok : summary lines caller pc = some (target, first, second, dst, c, o)) :
    ∃ s, selectSite lines caller pc = some s ∧
      (s.callee, s.first.val, s.second.val, s.dst.val, s.body.contract) =
        (target, first, second, dst, c) ∧
      ∀ (actual : Nat → Ref) (ends : Storage → Nat) (now deadline : Nat),
        (actual o.parameter).permission = .shared → now < deadline →
        deadline ≤ (actual o.parameter).expires → deadline ≤ ends (actual o.parameter).storage →
        lend s.body actual ends now deadline = some { instantiate actual o with expires := deadline } := by
  cases hs : selectSite lines caller pc with
  | none => simp [summary, hs] at ok
  | some s =>
    cases hi : infer s.body with
    | none => simp [summary, hs, hi] at ok
    | some derived =>
      by_cases hf : fits s.body.contract derived = true
      · simp [summary, hs, hi, hf, guard] at ok
        obtain ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩ := ok
        exact ⟨s, rfl, rfl, fun actual ends now deadline =>
          lend_of_inferred s.body derived actual ends now deadline hi hf⟩
      · simp [summary, hs, hi, hf, guard, failure] at ok

#print axioms file_lending
#print axioms transfer_origin
end Vva.Lending
