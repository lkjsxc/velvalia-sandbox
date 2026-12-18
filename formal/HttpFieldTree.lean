namespace Vva.HttpRejection.EarlierField

/-- Each question comes from a live caller operand or a proved call result. -/
inductive Question where
  | matched (call : Nat)
  | stored (slot : Nat)
  | occupied (slot : Nat)
  | accepted (call : Nat)
  deriving DecidableEq, BEq, Repr

inductive Value where
  | original (slot : Nat)
  | word (n : Nat)
  | unit
  | literal (bytes : String)
  | shared (v : Value)
  | predicate (q : Question) (positive : Bool)
  | variant (tag : Nat) (payload : Value)
  | payload (call : Nat)
  | field (call index : Nat)
  | shell
  deriving DecidableEq, BEq, Repr

abbrev Slots := List (Nat × Value)

inductive Exit where
  | error400 (pc : Nat)
  | resume (changes : Slots)
  deriving DecidableEq, BEq, Repr

inductive Tree where
  | leaf (exit : Exit)
  | ask (q : Question) (yes no : Tree)
  deriving DecidableEq, BEq, Repr

def Tree.eval (answers : Question → Bool) : Tree → Exit
  | .leaf e => e
  | .ask q t f => (if answers q then t.eval answers else f.eval answers)

inductive Step (S : Type) where
  | done (e : Exit)
  | next (s : S)
  | ask (q : Question) (yes no : S)

/-- Execute every admissible outcome of each decoded instruction. Running out
    of fuel rejects the body, even on a single feasible branch. -/
def trace (step : S → Option (Step S)) : Nat → S → Option Tree
  | 0, _ => none
  | n+1, s => do
    match ← step s with
    | .done e => return .leaf e
    | .next t => trace step n t
    | .ask q t f => return .ask q (← trace step n t) (← trace step n f)

inductive Execution (step : S → Option (Step S)) (answers : Question → Bool) : S → Exit → Prop
  | done (h : step s = some (.done e)) : Execution step answers s e
  | next (h : step s = some (.next t)) (tail : Execution step answers t e) : Execution step answers s e
  | ask (h : step s = some (.ask q t f))
      (tail : Execution step answers (if answers q then t else f) e) : Execution step answers s e

theorem trace_exec {step : S → Option (Step S)} {n : Nat} {s : S} {tree : Tree}
    (ok : trace step n s = some tree) (answers : Question → Bool) :
    Execution step answers s (tree.eval answers) := by
  induction n generalizing s tree with
  | zero => simp [trace] at ok
  | succ n ih =>
    cases h : step s with
    | none => simp [trace,h] at ok
    | some op =>
      cases op with
      | done e =>
        simp [trace,h] at ok
        subst tree
        exact .done h
      | next t =>
        exact .next h (ih (by simpa [trace,h] using ok))
      | ask q t f =>
        cases ht : trace step n t <;> cases hf : trace step n f <;> simp [trace,h,ht,hf] at ok
        subst tree
        apply Execution.ask h
        cases cond : answers q <;> simp [Tree.eval,cond]
        · exact ih hf
        · exact ih ht

private def update (slot : Nat) (v : Value) := Tree.leaf (.resume [(slot,v)])

private def checkedValue (slot call ret : Nat) :=
  Tree.ask (.accepted call) (update slot (.variant 1 (.payload call))) (.leaf (.error400 ret))

private def uniqueValue (slot call dupRet errRet : Nat) :=
  Tree.ask (.occupied slot) (.leaf (.error400 dupRet)) (checkedValue slot call errRet)

private def connection (close : Value) : Tree :=
  let result := fun keep => Tree.leaf (.resume [(211,close),(213,keep)])
  .ask (.stored 213) (result (.word 1)) (result (.field 1172 1))

/-- Every accepted fallible call contributes its own successful payload.
    The two connection bits OR into the previous flags independently. -/
def expected : Tree :=
  let conn := Tree.ask (.accepted 1172)
    (.ask (.stored 211) (connection (.word 1)) (connection (.field 1172 0)))
    (.leaf (.error400 1212))
  let host := Tree.ask (.stored 197) (.leaf (.error400 722))
    (.ask (.accepted 687) (update 197 (.word 1)) (.leaf (.error400 722)))
  let arms := [(679,host), (740,uniqueValue 199 783 775 823), (840,update 201 (.word 1)),
    (853,update 203 (.word 1)), (866,uniqueValue 205 910 901 950),
    (967,uniqueValue 207 1011 1002 1051), (1068,uniqueValue 209 1112 1103 1152), (1169,conn)]
  arms.foldr (fun (pc,yes) no => .ask (.matched pc) yes no) (.leaf (.resume []))

#print axioms trace_exec
end Vva.HttpRejection.EarlierField
