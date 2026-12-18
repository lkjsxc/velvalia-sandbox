import LoanScope
import Exclusive

namespace Vva.Lending.Cases

def env : Ref := ⟨⟨11, 1⟩, [], .shared, 24⟩
def input : Ref := ⟨⟨73, 4⟩, [3, 1], .shared, 18⟩
def ends (s : Storage) : Nat := if s = input.storage then 13 else 30

/-- Observe the destination in the suspended caller after the real call-site
    transfer. Ancestor paths and storage generations are deliberately nonzero. -/
def observe (rows : List String) (caller pc : Nat) (x y : Ref) (now deadline : Nat) : Option Ref := do
  let s ← selectSite rows caller pc
  let pre := setSlot (setSlot (fun _ => none) s.first (some x)) s.second (some y)
  let post ← transfer s pre ends now deadline
  post s.dst

example : fits ⟨.bound, 1⟩ ⟨1, []⟩ = true := by decide
example : fits ⟨.exact, 1⟩ ⟨1, [0]⟩ = false := by decide
example : issue ends 9 13 input = some { input with expires := 13 } := by decide
example : issue ends 13 13 input = none := by decide
example : issue ends 9 14 input = none := by decide
example : issue ends 9 13 { input with expires := 12 } = none := by decide

/-- The caller supplies the complete set of further competing live loans. -/
def exclusiveObservation (rows : List String) (token : Ref) (outside : List Ref)
    (extra : Option Ref := none) : Option Ref := do
  let s ← selectSiteAs .exclusive rows 3 1
  let zero ← Input.slot s.n "0"
  let pre := setSlot (setSlot (setSlot (fun _ => none) zero extra) s.first (some env)) s.second (some token)
  let post ← Exclusive.transferExact s pre outside ends 9 12
  post s.dst

def token : Ref := { input with permission := .exclusive }

end Vva.Lending.Cases
