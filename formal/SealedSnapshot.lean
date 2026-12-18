import SealedOwners

/-! Read the complete small Snapshot provider and its unchanged probe. The
    first three numeric function slots form a closed scalar table for formal2.
    The other four provider bodies are decoded here. Unknown shapes decline. -/
namespace Vva.Sealed.Snapshot
open Calls

def device : Principal := ⟨1, 1⟩
def app : Principal := ⟨1, 2⟩
def surface : Surface := ⟨device, 0, 5, 6, 7, 8, 0, 1⟩
def edge : Edge := ⟨app, 0, surface⟩
def laws (_ : Surface) : Meaning := ⟨fun _ => some 50⟩

/-- The unchanged client observes the individual reads and their XOR.
    The law refers to object zero twice, not two objects of the same type. -/
def client : Code := .make (.literal 0) (.useLaw 0 0
  (.read .left 0 (.emit (.reg 0) (.read .right 0 (.emit (.reg 0)
    (.ret (.xor (.reg 1) (.reg 0))))))))

structure Physical where
  word : Word

structure File where
  scalarRows : List String
  fs : List Function
  initial : Word
  leftTarget : Nat
  rightTarget : Nat
  modelTarget : Nat

private def instructions (block : List String) (header : String) (tys : List Nat) :
    Option (List (List String)) := do
  let h :: tail := block | none
  guard (h == header)
  let (ls, ops) := tail.span (fun l => (Bundle.localType l).isSome)
  guard ((← ls.mapM Bundle.localType) == tys)
  ops.mapM Bundle.opWords

private def view (block : List String) (name : String) : Option Nat := do
  let head ← block.head?
  guard (Bundle.memberHeader head name " 1 3")
  let [["read","1","copy","0","deref","field","0"], ["call","2",idx,"1"],
       ["drop","0"], ["return","2"]] ← instructions block head [21,3,3]
    | none
  let n ← Input.decimal idx.toList
  guard (n < 3)
  return n

def parse (rows : List String) : Option File := do
  let table ← Bundle.parse rows
  guard (table.types[20]? == some "type \"Snapshot\" struct sealed move \"word\" 3" &&
    table.types[21]? == some "type \"&t20\" ref shared 20")
  let [l,r,d,probe,modelExport,o,lv,rv,mv] := table.bodies | none
  guard (table.members == [(20,[5,6,7,8])] && Bundle.wordViewForwarder modelExport "model" 8)
  guard (l.head? == some "fn \"left\" 1 3" && r.head? == some "fn \"right\" 1 3" &&
    d.head? == some "fn \"decode\" 1 3")
  let kernels := ["velvalia-ir 1"] ++ table.types ++ [l,r,d].flatMap (· ++ ["endfn"])
  let fs ← parseProgram kernels
  let head ← o.head?
  guard (Bundle.memberHeader head "open" " 0 20")
  let [["int","0",n], ["struct","1","0"], ["return","1"]] ← instructions o head [3,20] | none
  let initial ← Input.decimal n.toList
  guard (initial < 2^63)
  let leftTarget ← view lv "left_view"
  let rightTarget ← view rv "right_view"
  let modelTarget ← view mv "model"
  let ops ← instructions probe "fn \"probe\" 0 3" [20,20,21,3,21,3,3]
  guard (ops == [["call","0","5"], ["assign","0","1"], ["borrow","2","shared","1"],
    ["call","3","6","2"], ["borrow","4","shared","1"], ["call","5","7","4"],
    ["binary","6","\"^\"","3","5"], ["drop","1"], ["return","6"]])
  return ⟨kernels, fs, BitVec.ofNat 64 initial, leftTarget, rightTarget, modelTarget⟩

def File.invoke (f : File) (slot : Nat) (q : Word) : Option Word :=
  Calls.run id Bin.eval f.fs f.fs.length slot [q]

def File.package (f : File) : Package Physical where
  surface := surface
  body := ⟨fun _ => some ⟨f.initial⟩,
    fun side s => f.invoke (match side with | .left => f.leftTarget | .right => f.rightTarget) s.word,
    fun _ => none⟩
  model s := (f.invoke f.modelTarget s.word).getD 0

def variableWord : Expr := .arg 0
def inverted : Expr := .bin .xor variableWord (.lit 15)

/-- An exact expression for each actual numeric target. The witness must
    also show the model body returns normally for every physical word. -/
def replay (f : File) (e : Expr) : Bool :=
  [f.leftTarget, f.rightTarget, f.modelTarget].all
    (fun i => certifies f.scalarRows i [variableWord] e) &&
  decide (e.eval (fun _ => f.initial) = 50)

theorem scalarBody (f : File) (parsed : parseProgram f.scalarRows = some f.fs)
    (slot : Nat) (e : Expr) (cert : certifies f.scalarRows slot [variableWord] e = true) :
    ∀ q, f.invoke slot q = some (e.eval (fun _ => q)) ∧
      ∀ w, Returns f.fs slot [q] w ↔ w = e.eval (fun _ => q) := by
  obtain ⟨gs,hg,eval⟩ := file_result _ _ _ _ cert
  have he := Option.some.inj (hg.symm.trans parsed)
  subst gs
  obtain ⟨gs,hg,sem⟩ := certified_return _ _ _ _ cert
  have he := Option.some.inj (hg.symm.trans parsed)
  subst gs
  exact fun q => ⟨eval (fun _ => q), sem (fun _ => q)⟩

theorem publish (f : File) (parsed : parseProgram f.scalarRows = some f.fs)
    (e : Expr) (proof : replay f e = true) :
    Linked edge edge f.package laws client := by
  obtain ⟨all,init⟩ := Bool.and_eq_true_iff.mp proof
  have bodies := List.all_eq_true.mp all
  have l := scalarBody f parsed _ e (bodies f.leftTarget (by simp))
  have r := scalarBody f parsed _ e (bodies f.rightTarget (by simp))
  have d := scalarBody f parsed _ e (bodies f.modelTarget (by simp))
  refine ⟨by decide, rfl, ⟨?_, ?_⟩⟩
  · intro _
    simpa [File.package, laws, (d f.initial).1] using
      congrArg some (of_decide_eq_true init)
  · intro side s
    cases side <;> simp [File.package, (l s.word).1, (r s.word).1, (d s.word).1]

/-- A single physical word with incompatible observations excludes *every*
    choice of decoder, even one unrelated to the declared model function. -/
theorem noCommonModel (f : File) (different :
    f.invoke f.leftTarget 0 ≠ f.invoke f.rightTarget 0) :
    ¬ ∃ decode, Implements f.package.body (laws surface) decode := by
  rintro ⟨decode, h⟩
  exact different ((h.read .left ⟨0⟩).trans (h.read .right ⟨0⟩).symm)

#print axioms scalarBody
#print axioms publish
#print axioms noCommonModel
end Vva.Sealed.Snapshot
