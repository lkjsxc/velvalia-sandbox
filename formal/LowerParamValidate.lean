import LowerParamDecode
import LowerParamIR

/-! Check every live scalar at every IR cut against independently decoded
native storage. Arbitrary input atoms also certify normal-return restoration. -/
namespace Vva.LowerParamValidate
open IRStep LowerParamStorage

structure Mapping where
  address : Nat
  locations : List Loc
  deriving DecidableEq, Repr

def initialNative (entry : Nat) : LowerParamDecode.Symbolic :=
  ⟨entry,identitySymbols,none⟩

def oneLocal (xs : LowerParamIR.Slots) (locations : List Loc)
    (symbols : Symbols) (i : Nat) : Bool :=
  match LowerParamIR.get xs i with
  | none => true
  | some v => (locations[i]?).any fun loc => symbols loc == v.2

def liveMatch (p : Program) (q : LowerParamIR.Point) (map : Mapping)
    (native : LowerParamDecode.Symbolic) : Bool :=
  (LowerParamIR.liveAt p q.pc).all (oneLocal q.locals map.locations native.cells)

def savedMatch (native : LowerParamDecode.Symbolic) : Bool :=
  savedRegisters.all fun loc => native.cells loc == .input loc

def checkCut (p : Program) (code : LowerParamDecode.Code) (entry fuel : Nat)
    (q : LowerParamIR.Point) (map : Mapping) : Bool :=
  let candidate := if q.returned.isSome
    then LowerParamDecode.runTerminal code fuel (initialNative entry)
    else LowerParamDecode.runTo code fuel map.address (initialNative entry)
  match candidate with
  | none => false
  | some native =>
    liveMatch p q map native && native.pc == map.address && native.returned == q.returned &&
      (q.returned.isNone || savedMatch native)

def checkAll (p : Program) (code : LowerParamDecode.Code) (entry fuel : Nat) :
    List LowerParamIR.Point → List Mapping → Bool
  | [],[] => true
  | q::qs,m::ms => checkCut p code entry fuel q m && checkAll p code entry fuel qs ms
  | _,_ => false

def ordered : List Mapping → Bool
  | [] | [_] => true
  | a::b::rest => a.address ≤ b.address && ordered (b::rest)

def finished (qs : List LowerParamIR.Point) : Bool :=
  qs.any fun q => q.returned.isSome

def validate (f : LowerParamIR.Function) (bytes : List LowerDecode.Byte)
    (entry frameBytes fuel : Nat) (maps : List Mapping) : Bool :=
  match LowerParamDecode.decode bytes entry frameBytes with
  | none => false
  | some code =>
    let qs := LowerParamIR.cuts f.program f.params
    LowerParamDecode.forward code && ordered maps && finished qs && checkAll f.program code entry fuel qs maps

theorem get_in_range {xs : LowerParamIR.Slots} {i v}
    (read : LowerParamIR.get xs i = some v) : i < xs.length := by
  by_cases inside : i < xs.length
  · exact inside
  · have gone : xs[i]? = none := List.getElem?_eq_none_iff.mpr (Nat.le_of_not_gt inside)
    simp [LowerParamIR.get,gone] at read

theorem live_symbols {p q map native}
    (accepted : liveMatch p q map native = true) {i v}
    (needed : i ∈ LowerParamIR.liveAt p q.pc)
    (read : LowerParamIR.get q.locals i = some v) :
    ∃ loc, map.locations[i]? = some loc ∧ native.cells loc = v.2 := by
  have each := List.all_eq_true.mp accepted i needed
  cases hm : map.locations[i]? with
  | none => simp [oneLocal,read,hm] at each
  | some loc =>
    refine ⟨loc,rfl,?_⟩
    simpa [oneLocal,read,hm] using each

/-- Quantifies over every concrete live local, not only the current result. -/
theorem live_correspondence {p q map native}
    (accepted : liveMatch p q map native = true) (inputs : Cells)
    {i ty word}
    (needed : i ∈ LowerParamIR.liveAt p q.pc)
    (read : (LowerParamIR.concrete inputs q).get i =
      some (.word ty word .plain)) :
    ∃ loc, map.locations[i]? = some loc ∧
      (LowerParamDecode.evalState inputs native).cells loc = word := by
  rw [LowerParamIR.get_sound] at read
  cases hr : LowerParamIR.get q.locals i with
  | none => simp [hr] at read
  | some v =>
    have same : LowerParamIR.value inputs v = .word ty word .plain :=
      Option.some.inj (by simpa only [hr,Option.map_some] using read)
    have bits : evalAtom inputs v.2 = word :=
      (IRStepConcrete.Val.word.inj same).2.1
    obtain ⟨loc,place,atom⟩ := live_symbols accepted needed hr
    exact ⟨loc,place,by simp [LowerParamDecode.evalState,evalSymbols,atom,bits]⟩

theorem saved_restored {native} (accepted : savedMatch native = true)
    (inputs : Cells) :
    ∀ loc ∈ savedRegisters, (LowerParamDecode.evalState inputs native).cells loc =
      inputs loc := by
  intro loc member
  have atom : native.cells loc = .input loc :=
    beq_iff_eq.mp (List.all_eq_true.mp accepted loc member)
  simp [LowerParamDecode.evalState,evalSymbols,atom,evalAtom]

theorem cut_details {p code entry fuel q map}
    (accepted : checkCut p code entry fuel q map = true) :
    ∃ native, liveMatch p q map native = true ∧ native.pc = map.address ∧ native.returned = q.returned ∧
      (q.returned.isSome = true → savedMatch native = true) ∧
      ∀ inputs, LowerMachine.Trace (LowerParamDecode.step code)
        (LowerParamDecode.evalState inputs (initialNative entry))
        (LowerParamDecode.evalState inputs native) := by
  cases returned : q.returned with
  | none =>
    cases ran : LowerParamDecode.runTo code fuel map.address (initialNative entry) with
    | none => simp [checkCut,returned,ran] at accepted
    | some native =>
      simp only [checkCut,returned,Option.isSome_none,Bool.false_eq_true,if_false,
        ran,Option.isNone_none,Bool.true_or,Bool.and_true,Bool.and_eq_true,
        beq_iff_eq] at accepted
      exact ⟨native,accepted.1.1,accepted.1.2,by simpa [returned] using accepted.2,
        by simp [returned],fun inputs => LowerParamDecode.runTo_sound ran inputs⟩
  | some result =>
    cases ran : LowerParamDecode.runTerminal code fuel (initialNative entry) with
    | none => simp [checkCut,returned,ran] at accepted
    | some native =>
      simp only [checkCut,returned,Option.isSome_some,if_true,ran,Option.isNone_some,
        Bool.false_or,Bool.and_eq_true,beq_iff_eq] at accepted
      exact ⟨native,accepted.1.1.1,accepted.1.1.2,by simpa [returned] using accepted.1.2,
        fun _ => accepted.2,fun inputs => LowerParamDecode.runTerminal_sound ran inputs⟩

theorem all_cut_details {p code entry fuel qs maps}
    (accepted : checkAll p code entry fuel qs maps = true) {q}
    (member : q ∈ qs) :
    ∃ map ∈ maps, checkCut p code entry fuel q map = true := by
  induction qs generalizing maps with
  | nil => simp at member
  | cons head rest ih =>
    cases maps with
    | nil => simp [checkAll] at accepted
    | cons map maps =>
      simp only [checkAll,Bool.and_eq_true] at accepted
      cases List.mem_cons.mp member with
      | inl same => exact ⟨map,by simp,by simpa [same] using accepted.1⟩
      | inr tail =>
        obtain ⟨m,hm,h⟩ := ih accepted.2 tail
        exact ⟨m,by simp [hm],h⟩

theorem accepted_details {f bytes entry frameBytes fuel maps}
    (accepted : validate f bytes entry frameBytes fuel maps = true) :
    ∃ code, LowerParamDecode.decode bytes entry frameBytes = some code ∧
      LowerParamDecode.forward code = true ∧ ordered maps = true ∧
      finished (LowerParamIR.cuts f.program f.params) = true ∧
      checkAll f.program code entry fuel (LowerParamIR.cuts f.program f.params) maps = true := by
  cases decoded : LowerParamDecode.decode bytes entry frameBytes with
  | none => simp [validate,decoded] at accepted
  | some code =>
    simp only [validate,decoded,Bool.and_eq_true] at accepted
    exact ⟨code,rfl,accepted.1.1.1,accepted.1.1.2,accepted.1.2,accepted.2⟩

theorem every_cutpoint {f bytes entry frameBytes fuel maps}
    (accepted : validate f bytes entry frameBytes fuel maps = true) :
    ∃ code, LowerParamDecode.decode bytes entry frameBytes = some code ∧
      ∀ q ∈ LowerParamIR.cuts f.program f.params,
        ∃ map ∈ maps, ∃ native,
          native.pc = map.address ∧ native.returned = q.returned ∧
          ∀ inputs,
            PointFacts.Reach (LowerParamIR.Start f.program f.params inputs)
              (IRStepConcrete.Edge f.program) q.pc (LowerParamIR.concrete inputs q) ∧
            LowerMachine.Trace (LowerParamDecode.step code)
              (LowerParamDecode.evalState inputs (initialNative entry))
              (LowerParamDecode.evalState inputs native) ∧
            (∀ i ∈ LowerParamIR.liveAt f.program q.pc, ∀ ty word,
              (LowerParamIR.concrete inputs q).get i = some (.word ty word .plain) →
              ∃ loc, map.locations[i]? = some loc ∧
                (LowerParamDecode.evalState inputs native).cells loc = word) := by
  obtain ⟨code,decoded,_forward,_ordered,_finished,checks⟩ := accepted_details accepted
  refine ⟨code,decoded,?_⟩
  intro q member
  obtain ⟨map,mapMember,check⟩ := all_cut_details checks member
  obtain ⟨native,live,position,out,_saved,path⟩ := cut_details check
  exact ⟨map,mapMember,native,position,out,fun inputs =>
    ⟨LowerParamIR.every_cut_reachable member inputs,path inputs,
      fun _ needed _ _ read => live_correspondence live inputs needed read⟩⟩

/-- Normal return exists and restores arbitrary incoming saved cells. -/
theorem normal_return {f bytes entry frameBytes fuel maps}
    (accepted : validate f bytes entry frameBytes fuel maps = true) :
    ∃ code, LowerParamDecode.decode bytes entry frameBytes = some code ∧
      ∃ q ∈ LowerParamIR.cuts f.program f.params, ∃ native result,
        q.returned = some result ∧ native.returned = some result ∧
        ∀ inputs,
          PointFacts.Reach (LowerParamIR.Start f.program f.params inputs)
            (IRStepConcrete.Edge f.program) q.pc (LowerParamIR.concrete inputs q) ∧
          LowerMachine.Trace (LowerParamDecode.step code)
            (LowerParamDecode.evalState inputs (initialNative entry))
            (LowerParamDecode.evalState inputs native) ∧
          ∀ loc ∈ savedRegisters,
            (LowerParamDecode.evalState inputs native).cells loc = inputs loc := by
  obtain ⟨code,decoded,_forward,_ordered,done,checks⟩ := accepted_details accepted
  obtain ⟨q,member,returned⟩ := List.any_eq_true.mp done
  obtain ⟨map,_mapMember,check⟩ := all_cut_details checks member
  obtain ⟨native,_live,_position,out,saved,path⟩ := cut_details check
  cases hq : q.returned with
  | none => simp [hq] at returned
  | some result =>
    refine ⟨code,decoded,q,member,native,result,hq,by rw [out,hq],?_⟩
    intro inputs
    exact ⟨LowerParamIR.every_cut_reachable member inputs,path inputs,
      saved_restored (saved returned) inputs⟩

/-- Forward execution makes each reached native cut unique, so the storage
relation applies to every execution at that cut, not just the witness trace. -/
theorem every_execution_at_cut {f bytes entry frameBytes fuel maps}
    (accepted : validate f bytes entry frameBytes fuel maps = true) :
    ∃ code, LowerParamDecode.decode bytes entry frameBytes = some code ∧
      ∀ q ∈ LowerParamIR.cuts f.program f.params, q.returned = none →
        ∃ map ∈ maps, ∀ inputs observed,
          LowerMachine.Trace (LowerParamDecode.step code)
            (LowerParamDecode.evalState inputs (initialNative entry)) observed →
          observed.pc = map.address → observed.returned = none →
          ∀ i ∈ LowerParamIR.liveAt f.program q.pc, ∀ ty word,
            (LowerParamIR.concrete inputs q).get i = some (.word ty word .plain) →
            ∃ loc, map.locations[i]? = some loc ∧ observed.cells loc = word := by
  obtain ⟨code,decoded,forward,_ordered,_finished,checks⟩ := accepted_details accepted
  refine ⟨code,decoded,?_⟩
  intro q member running
  obtain ⟨map,mapMember,check⟩ := all_cut_details checks member
  obtain ⟨native,live,position,out,_saved,path⟩ := cut_details check
  refine ⟨map,mapMember,?_⟩
  intro inputs observed observedPath observedPC observedLive i needed ty word read
  have same : LowerParamDecode.evalState inputs native = observed :=
    LowerParamDecode.cutpoint_unique forward (path inputs) observedPath
      (by simpa [LowerParamDecode.evalState,position] using observedPC.symm)
      (by simp [LowerParamDecode.evalState,out,running]) observedLive
  rw [← same]
  exact live_correspondence live inputs needed read

theorem every_terminal_execution {f bytes entry frameBytes fuel maps}
    (accepted : validate f bytes entry frameBytes fuel maps = true) :
    ∃ code, LowerParamDecode.decode bytes entry frameBytes = some code ∧
      ∀ inputs observed,
        LowerMachine.Trace (LowerParamDecode.step code)
          (LowerParamDecode.evalState inputs (initialNative entry)) observed →
        observed.returned.isSome = true →
        ∃ q ∈ LowerParamIR.cuts f.program f.params, ∃ result,
          q.returned = some result ∧ observed.returned = some (evalAtom inputs result) ∧
          PointFacts.Reach (LowerParamIR.Start f.program f.params inputs)
            (IRStepConcrete.Edge f.program) q.pc (LowerParamIR.concrete inputs q) ∧
          ∀ loc ∈ savedRegisters, observed.cells loc = inputs loc := by
  obtain ⟨code,decoded,q,member,native,result,sourceOut,nativeOut,all⟩ :=
    normal_return accepted
  refine ⟨code,decoded,?_⟩
  intro inputs observed path finished
  obtain ⟨reachable,expected,saved⟩ := all inputs
  have terminal : (LowerParamDecode.evalState inputs native).returned.isSome = true := by
    simp [LowerParamDecode.evalState,nativeOut]
  have same := LowerMachine.terminal_unique expected path
    (LowerParamDecode.terminal_stuck terminal) (LowerParamDecode.terminal_stuck finished)
  refine ⟨q,member,result,sourceOut,?_,reachable,?_⟩
  · rw [← same]
    simp [LowerParamDecode.evalState,nativeOut]
  · rw [← same]
    exact saved

/-- Public byte/IR entry: decoded numeric function identity is part of
acceptance; no caller-provided abstract program is treated as authoritative. -/
def validateIR (rows : List String) (fid : Nat) (bytes : List LowerDecode.Byte)
    (entry frameBytes fuel : Nat) (maps : List Mapping) : Bool :=
  match LowerParamIR.decode rows fid with
  | none => false
  | some f => validate f bytes entry frameBytes fuel maps

theorem ir_binding {rows fid bytes entry frameBytes fuel maps}
    (accepted : validateIR rows fid bytes entry frameBytes fuel maps = true) :
    ∃ f, LowerParamIR.decode rows fid = some f ∧
      validate f bytes entry frameBytes fuel maps = true := by
  cases decoded : LowerParamIR.decode rows fid with
  | none => simp [validateIR,decoded] at accepted
  | some f => exact ⟨f,rfl,by simpa [validateIR,decoded] using accepted⟩

def terminalAtom (qs : List LowerParamIR.Point) (expected : Atom) : Bool :=
  qs.all fun q => q.returned.isNone || q.returned == some expected

theorem terminal_atom_sound {qs expected q result}
    (checked : terminalAtom qs expected = true) (member : q ∈ qs)
    (returned : q.returned = some result) : result = expected := by
  have h := List.all_eq_true.mp checked q member
  simpa [returned] using h

theorem present_getD {x : Option A} (present : x.isSome = true) (fallback : A) :
    x = some (x.getD fallback) := by
  cases x with
  | none => simp at present
  | some a => rfl

/-- One actual terminal counterexample refutes every proposed cutpoint plan.
This prevents a bad producer from evading refusal by changing its certificate. -/
theorem wrong_return_refuses {f bytes entry frameBytes code expected inputs observed word}
    (decoded : LowerParamDecode.decode bytes entry frameBytes = some code)
    (shape : terminalAtom (LowerParamIR.cuts f.program f.params) expected = true)
    (path : LowerMachine.Trace (LowerParamDecode.step code)
      (LowerParamDecode.evalState inputs (initialNative entry)) observed)
    (returned : observed.returned = some word)
    (wrong : word ≠ evalAtom inputs expected) (fuel : Nat) (maps : List Mapping) :
    validate f bytes entry frameBytes fuel maps = false := by
  cases accepted : validate f bytes entry frameBytes fuel maps with
  | false => rfl
  | true =>
    obtain ⟨actual,actualDecoded,all⟩ := every_terminal_execution accepted
    have same : actual = code := Option.some.inj (actualDecoded.symm.trans decoded)
    subst actual
    obtain ⟨q,member,result,sourceOut,nativeOut,_reach,_saved⟩ :=
      all inputs observed path (by simp [returned])
    have resultEq := terminal_atom_sound shape member sourceOut
    subst result
    exact False.elim (wrong (Option.some.inj (returned.symm.trans nativeOut)))

theorem bad_saved_refuses {f bytes entry frameBytes code inputs observed loc}
    (decoded : LowerParamDecode.decode bytes entry frameBytes = some code)
    (path : LowerMachine.Trace (LowerParamDecode.step code)
      (LowerParamDecode.evalState inputs (initialNative entry)) observed)
    (returned : observed.returned.isSome = true)
    (saved : loc ∈ savedRegisters) (wrong : observed.cells loc ≠ inputs loc)
    (fuel : Nat) (maps : List Mapping) :
    validate f bytes entry frameBytes fuel maps = false := by
  cases accepted : validate f bytes entry frameBytes fuel maps with
  | false => rfl
  | true =>
    obtain ⟨actual,actualDecoded,all⟩ := every_terminal_execution accepted
    have same : actual = code := Option.some.inj (actualDecoded.symm.trans decoded)
    subst actual
    obtain ⟨_q,_member,_result,_sourceOut,_nativeOut,_reach,restored⟩ :=
      all inputs observed path returned
    exact False.elim (wrong (restored loc saved))

#print axioms terminal_atom_sound
#print axioms present_getD
#print axioms wrong_return_refuses
#print axioms bad_saved_refuses
#print axioms ir_binding
#print axioms every_execution_at_cut
#print axioms every_terminal_execution
#print axioms get_in_range
#print axioms live_symbols
#print axioms live_correspondence
#print axioms saved_restored
#print axioms cut_details
#print axioms all_cut_details
#print axioms accepted_details
#print axioms every_cutpoint
#print axioms normal_return
end Vva.LowerParamValidate
