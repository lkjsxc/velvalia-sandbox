import HttpRequestPaths
import HttpMethodProgress
import HttpHeaderPaths

namespace Vva.HttpRejection.RequestEntry
open Vva.Input Framing

/-- Origins of the values live on supported request paths. The two cursor
    symbols stand for the scalar left by each certified byte scan. -/
inductive Origin where
  | wire | methods | lineResult | linePair | line | headers | methodParts | targetParts
  | method | remainder | target | version | methodCursor | targetCursor
  | word (n : Nat) | literal (hex : String) | unit | absent
  deriving DecidableEq, Repr

abbrev Frame := List (String × Origin)

private def flag (v : Bool) := Origin.word (if v then 1 else 0)
private def truth : Origin → Option Bool
  | .word 0 => some false | .word 1 => some true | _ => none

private def store (f : Frame) (k : String) (v : Origin) : Option Frame := do
  guard ((f.lookup k).isNone)
  return (k,v) :: f

private def pop (f : Frame) (k : String) : Option (Origin × Frame) := do
  return (← f.lookup k, f.eraseP (·.1 == k))

private def project : Origin → String → Option Origin
  | .linePair,"0" => some .line | .linePair,"1" => some .headers
  | .methodParts,"0" => some .method | .methodParts,"1" => some .remainder
  | .targetParts,"0" => some .target | .targetParts,"1" => some .version
  | .methodParts,"2" | .targetParts,"2" => some (.word 1)
  | _,_ => none

/-- Both version comparisons must use the same version and the actual short
    circuit order. HEAD and allowlist outcomes are independent inputs here. -/
private def answer (sites : NameSites) (v11 head allowed : Bool) (fn : Nat) (args : List Origin) :
    Option Origin := do
  match args with
  | [.wire] => guard (fn == sites.crlf); return .lineResult
  | [.line,.word 32] => guard (fn == sites.split); return .methodParts
  | [.remainder,.word 32] => guard (fn == sites.split); return .targetParts
  | [.method] | [.target] => guard (fn == sites.emptiness); return flag false
  | [.version,.literal "485454502f312e31"] => guard (fn == sites.methodEq); return flag v11
  | [.version,.literal "485454502f312e30"] => guard (fn == sites.methodEq); return flag (!v11)
  | [.method,.literal "48454144"] => guard (fn == sites.methodEq); return flag head
  | [.method,.methods] => guard (fn == sites.allow); return flag allowed
  | _ => none

private def literalBytes (s : String) : Option String :=
  (["485454502f312e31","485454502f312e30","48454144"] : List String).find?
    fun hex => s == "\"" ++ hex ++ "\""

structure Program where
  sites : NameSites
  rows : Array (List String)
  jumps : List (Nat × Nat)

/-- The guard decoder tracks the scan view, cursor and temporaries. Keep
    writes and consuming operations in that frame, including at the cuts.
    A read of the saved view is shared. The excluded ranges are behind the
    error branches that supported input proves infeasible. -/
private def confined (lo hi : Nat) (view : String) (row : List String) : Bool := Id.run do
  let localSlot := fun (k : String) => k.toNat?.any fun n => lo ≤ n && n ≤ hi
  match row with
  | ["unit",d] | ["int",d,_] | ["drop",d] | ["if",d] => return localSlot d
  | ["assign",a,d] | ["unary",d,_,a] | ["call",d,_,a] | ["intrinsic",d,_,a] =>
    return localSlot a && localSlot d
  | ["read",d,"copy",a] | ["borrow",d,"shared",a,"deref"] =>
    return localSlot d && (a == view || localSlot a)
  | ["read",d,"copy",a,"deref","index",i] => return a == view && localSlot d && localSlot i
  | ["binary",d,_,a,b] => return [d,a,b].all localSlot
  | ["else"] | ["end"] | ["break"] | ["continue"] => return true
  | _ => return false

def guardFrames (rows : Array (List String)) : Bool := Id.run do
  for pc in [65:109] do
    if !(81 ≤ pc && pc ≤ 92) && !(rows[pc]?.any (confined 35 56 "18")) then return false
  for pc in [152:217] do
    if !(171 ≤ pc && pc ≤ 173 || 183 ≤ pc && pc ≤ 199) &&
        !(rows[pc]?.any (confined 78 108 "61")) then return false
  return true

private def sorted (f : Frame) := f.mergeSort (fun a b => a.1 ≤ b.1)

private def first : Frame :=
  [("0",.wire),("1",.methods),("13",.headers),("18",.method),("20",.remainder),
   ("22",.word 1),("35",.word 0)]

private def second : Frame :=
  [("61",.target),("63",.version),("65",.word 1),("78",.word 0),
   ("35",.methodCursor)] ++ first.filter (·.1 != "35")

def atHeader (head allowed : Bool) : Frame := sorted <|
  [("215",.headers),("191",flag head),("195",flag allowed),("78",.targetCursor),
   ("197",.word 0),("199",.absent),("201",.word 0),("203",.word 0),("205",.absent),
   ("207",.absent),("209",.absent),("211",.word 0),("213",.word 0)] ++
  second.filter (fun p => p.1 != "78" && p.1 != "13")

/-- Execute from the two live parser parameters through initialization. Each
    callee consumes its actual argument slots. A guard summary requires the
    entire incoming frame. All other reached instructions execute here. -/
def run (p : Program) (v11 head allowed : Bool) : Nat → Nat → Frame → Option Frame
  | 0,_,_ => none
  | fuel+1,pc,f => do
    if pc == 409 then return sorted f
    let go := run p v11 head allowed fuel
    let next := go (pc+1)
    let put := fun f k v => do next (← store f k v)
    if pc == 65 then
      guard (sorted f == sorted first)
      return ← go 109 (("35",.methodCursor) :: f.eraseP (·.1 == "35"))
    if pc == 152 then
      guard (sorted f == sorted second)
      return ← go 217 (("78",.targetCursor) :: f.eraseP (·.1 == "78"))
    match ← p.rows[pc]? with
    | ["read",d,"copy",a] | ["borrow",d,"shared",a,"deref"]
    | ["slice-borrow",d,"shared",a,"deref"] => put f d (← f.lookup a)
    | ["assign",a,d] =>
      let (v,f) ← pop f a
      put f d v
    | ["unit",d] => put f d .unit
    | ["int",d,n] => put f d (.word (← decimal n.toList))
    | ["text",d,lit] => put f d (.literal (← literalBytes lit))
    | ["variant",d,"0"] => put f d .absent
    | ["drop",a] | ["drop-if",a] => next (← pop f a).2
    | ["read",d,"copy",a,"field",field] => put f d (← project (← f.lookup a) field)
    | ["read",d,"copy",a,"variant","0","0"] =>
      guard (f.lookup a == some .lineResult)
      put f d .linePair
    | ["tag-test-place",d,"0",a] =>
      guard (f.lookup a == some .lineResult)
      put f d (flag true)
    | "call" :: d :: fn :: args =>
      let actual ← args.mapM (fun a => f.lookup a)
      let rest ← args.foldlM (fun slots a => (pop slots a).map Prod.snd) f
      put rest d (← answer p.sites v11 head allowed (← decimal fn.toList) actual)
    | ["unary",d,"\"!\"",a] =>
      let (v,f) ← pop f a
      put f d (flag (!(← truth v)))
    | ["if",a] =>
      let (v,f) ← pop f a
      if ← truth v then next f else go (← p.jumps.lookup pc) f
    | ["else"] => go (← p.jumps.lookup pc) f
    | ["end"] | ["loop"] =>
      guard ((p.jumps.lookup pc).isNone || p.rows[pc]? == some ["loop"])
      next f
    | _ => none

def enters (p : Program) (v11 head allowed : Bool) :=
  run p v11 head allowed 220 0 [("0",.wire),("1",.methods)] = some (atHeader head allowed)

def qualifies (p : Program) : Bool :=
  [false,true].all fun ver => [false,true].all fun head => [false,true].all fun allowed =>
    run p ver head allowed 220 0 [("0",.wire),("1",.methods)] == some (atHeader head allowed)

theorem allEntries (h : qualifies p = true) (ver head allowed : Bool) : enters p ver head allowed := by
  have atBool (f : Bool → Bool) (h : [false,true].all f = true) (x : Bool) : f x = true :=
    List.all_eq_true.mp h x (by cases x <;> simp)
  exact beq_iff_eq.mp (atBool _ (atBool _ (atBool _ h ver) head) allowed)

end Vva.HttpRejection.RequestEntry
