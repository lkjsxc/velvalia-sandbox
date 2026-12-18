import VectorFlow

/-! Exact selected-image binding to the shared, decoded row relation.
    No authored body patterns, local-number tables, or specimen-specific
    CFGs. All reachable predecessors at the actual push must agree on the
    receiver's owner and the pending item. -/
namespace Vva.VectorBinding
open VectorPoint AllocatorRefinement MovingVec PointFacts

structure PushSite where
  function : Nat
  pc : Nat
  descriptor : Nat
  receiver : Nat
  argument : Nat
  deriving DecidableEq, Repr

structure Binding where
  rows : List String
  site : PushSite
  runtime : List String
  native : NativeText

def siteMatches (p : IRStep.Program) (site : PushSite) : Bool :=
  let states := IRStep.bucket (IRStep.visitTable p) site.pc
  p.mode == .vector && !states.isEmpty &&
    (match p.code[site.pc]? with
      | some (.op (.push _ recv item)) => recv == site.receiver && item == site.argument
      | _ => false) &&
    states.all (fun s => IRStep.pushReady s site.descriptor site.receiver site.argument)

def bind (cert : Binding) (rows : List String) (site : PushSite)
    (runtime : List String) (text : NativeText) : Bool :=
  decide (cert.rows = rows ∧ cert.site = site ∧ cert.runtime = runtime ∧ cert.native = text) &&
  decide (decode runtime = some good) && nativeRecognized text &&
  match IRStep.decodeProgram rows site.function with
  | none => false
  | some p => siteMatches p site && IRStep.verify p

theorem bound (cert : Binding) (rows : List String) (site : PushSite)
    (runtime : List String) (text : NativeText) (ok : bind cert rows site runtime text = true) :
    cert.rows = rows ∧ cert.site = site ∧ cert.runtime = runtime ∧ cert.native = text ∧
    decode runtime = some good ∧ nativeRecognized text = true ∧
    ∃ p, IRStep.decodeProgram rows site.function = some p ∧ siteMatches p site = true ∧
      IRStep.verify p = true := by
  unfold bind at ok
  obtain ⟨ab,c⟩ := Bool.and_eq_true_iff.mp ok
  obtain ⟨ab',b'⟩ := Bool.and_eq_true_iff.mp ab
  obtain ⟨a,b⟩ := Bool.and_eq_true_iff.mp ab'
  have same : cert.rows = rows ∧ cert.site = site ∧ cert.runtime = runtime ∧ cert.native = text :=
    of_decide_eq_true a
  refine ⟨same.1,same.2.1,same.2.2.1,same.2.2.2,of_decide_eq_true b,b',?_⟩
  cases hp : IRStep.decodeProgram rows site.function with
  | none => simp [hp] at c
  | some p =>
    have pass : (siteMatches p site && IRStep.verify p) = true := by simpa [hp] using c
    exact ⟨p,rfl,(Bool.and_eq_true_iff.mp pass).1,(Bool.and_eq_true_iff.mp pass).2⟩

theorem actual_site {p : IRStep.Program} {site : PushSite}
    (m : siteMatches p site = true) (ok : IRStep.verify p = true)
    {s : IRStep.State} (path : Reach (IRStep.Start p) (IRStep.Edge p) site.pc s) :
    (∃ d, p.code[site.pc]? = some (.op (.push d site.receiver site.argument))) ∧
    IRStep.PushReady s site.descriptor site.receiver site.argument := by
  unfold siteMatches at m
  obtain ⟨left,all⟩ := Bool.and_eq_true_iff.mp m
  have code := (Bool.and_eq_true_iff.mp left).2
  constructor
  · split at code <;> try contradiction
    rename_i d recv item row
    have ids := Bool.and_eq_true_iff.mp code
    have r : recv = site.receiver := of_decide_eq_true ids.1
    have i : item = site.argument := of_decide_eq_true ids.2
    exact ⟨d,by simpa [r,i] using row⟩
  · exact IRStep.push_ready (List.all_eq_true.mp all s (IRStep.reachable ok _ _ path))

/-- No WellFormed, Valid, Exclusive, extent or prefix hypothesis at the
    intermediate site. The physical component is inferred by induction
    over the very same decoded logical transitions. -/
theorem bound_point (cert : Binding) (rows : List String) (site : PushSite)
    (runtime : List String) (text : NativeText) (ok : bind cert rows site runtime text = true)
    {host : Host} {ops : NativeOps} (hlaws : HostLaws host) (nlaws : NativeLaws ops) :
    ∃ p, IRStep.decodeProgram rows site.function = some p ∧
      ∀ (s : VectorPoint.State), Reach (VectorPoint.Start p)
        (VectorPoint.Edge p runtime text host ops) site.pc s →
        IRStep.PushReady s.logical site.descriptor site.receiver site.argument ∧
        HeapMatches s.logical.contents s.backing ∧
        ∀ fr, s.backing = some fr →
          Live (arm fr site.descriptor site.receiver) fr.counter ∧
          Armed (arm fr site.descriptor site.receiver) ∧ fr.counter < 6 := by
  obtain ⟨_,_,_,_,decoded,recognized,p,hp,m,verified⟩ := bound cert rows site runtime text ok
  refine ⟨p,hp,?_⟩
  intro s path
  have ready := (actual_site m verified (project_reach path)).2
  have heap := loop_invariant verified decoded recognized hlaws nlaws path
  exact ⟨ready,heap,fun fr back => at_push heap ready back⟩

/-- Composition with formal6, including the growth/retirement outcome.
    An initial null push is certified by bound_point and seed_effect;
    this theorem concerns the full non-null visit. -/
theorem bound_full (cert : Binding) (rows : List String) (site : PushSite)
    (runtime : List String) (text : NativeText) (ok : bind cert rows site runtime text = true)
    {host : Host} {ops : NativeOps} (hlaws : HostLaws host) (nlaws : NativeLaws ops) :
    ∃ p, IRStep.decodeProgram rows site.function = some p ∧
      ∀ (s : VectorPoint.State), Reach (VectorPoint.Start p)
        (VectorPoint.Edge p runtime text host ops) site.pc s →
        ∀ fr, s.backing = some fr →
        let a := arm fr site.descriptor site.receiver
        ∀ (_full : a.desc.length = a.desc.capacity) (choice : Choice) (base : Nat),
          PlacementAt a choice base →
          ∃ out, boundNativePush runtime text host ops a.heap a.desc a.counter choice base = some out ∧
            PushLaw a.heap a.desc (ghost a) a.counter [] choice out ∧
            match out with
            | .trapped t d => t = a.heap ∧ d = a.desc ∧ choice = .refuse
            | .pushed t d => Live (published a t d) (a.counter+1) ∧
                retired a (published a t d) ∧ choice ≠ .refuse := by
  obtain ⟨_,_,_,_,decoded,recognized,p,hp,m,verified⟩ := bound cert rows site runtime text ok
  refine ⟨p,hp,?_⟩
  intro s path fr back a full choice base place
  have ready := (actual_site m verified (project_reach path)).2
  have heap := loop_invariant verified decoded recognized hlaws nlaws path
  obtain ⟨liv,armed,test⟩ := at_push heap ready back
  exact full_transition liv armed test full decoded recognized hlaws nlaws choice base place

theorem program_verified {cert rows site runtime text p}
    (ok : bind cert rows site runtime text = true)
    (decoded : IRStep.decodeProgram rows site.function = some p) : IRStep.verify p = true := by
  obtain ⟨_,_,_,_,_,_,q,hq,_,verified⟩ := bound cert rows site runtime text ok
  have eq := Option.some.inj (hq.symm.trans decoded)
  simpa [eq] using verified

#print axioms bound
#print axioms actual_site
#print axioms bound_point
#print axioms bound_full
end Vva.VectorBinding
