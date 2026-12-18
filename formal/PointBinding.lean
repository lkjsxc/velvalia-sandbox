import PointRead
import IRStep

/-! Exact selected-image identity, now over the shared per-row relation.
    The old formal3 BoundsFacts witness remains an independent historical
    experiment; this binding no longer uses its compressed loop projection. -/
namespace Vva.PointBinding
open PointFacts IRStep

structure Site where
  function : Nat
  pc : Nat
  descriptor : Nat
  index : Nat
  deriving DecidableEq, Repr

structure Certificate where
  rows : List String
  site : Site

def siteMatches (p : Program) (site : Site) : Bool :=
  p.mode == .point && !(bucket (visitTable p) site.pc).isEmpty &&
  match p.code[site.pc]? with
  | some (.op (.readSlice _ base ix)) => base == site.descriptor && ix == site.index
  | _ => false

def bind (cert : Certificate) (rows : List String) (site : Site) : Bool :=
  decide (cert.rows = rows ∧ cert.site = site) &&
  match decodeProgram rows site.function with
  | none => false
  | some p => siteMatches p site && verify p

theorem bound (cert : Certificate) (rows : List String) (site : Site)
    (h : bind cert rows site = true) :
    cert.rows = rows ∧ cert.site = site ∧
    ∃ p, decodeProgram rows site.function = some p ∧ siteMatches p site = true ∧ verify p = true := by
  unfold bind at h
  have both := Bool.and_eq_true_iff.mp h
  have equal : cert.rows = rows ∧ cert.site = site := of_decide_eq_true both.1
  cases hp : decodeProgram rows site.function with
  | none => simp [hp] at both
  | some p =>
    have ok : (siteMatches p site && verify p) = true := by simpa [hp] using both.2
    exact ⟨equal.1,equal.2,p,rfl,(Bool.and_eq_true_iff.mp ok).1,(Bool.and_eq_true_iff.mp ok).2⟩

/-- Acceptance includes a real visit to the selected read; it is not a
    vacuous statement about an unreachable site. -/
theorem bound_reached (cert : Certificate) (rows : List String) (site : Site)
    (h : bind cert rows site = true) :
    ∃ p s, decodeProgram rows site.function = some p ∧
      Reach (Start p) (Edge p) site.pc s := by
  obtain ⟨_,_,p,hp,m,_⟩ := bound cert rows site h
  unfold siteMatches at m
  have present := (Bool.and_eq_true_iff.mp (Bool.and_eq_true_iff.mp m).1).2
  cases hb : bucket (visitTable p) site.pc with
  | nil => simp [hb] at present
  | cons s rest =>
    have mem : s ∈ bucket (visitTable p) site.pc := by simp [hb]
    exact ⟨p,s,hp,discovered_reachable mem⟩

/-- A concrete descriptor retains its referent, permission and extent in
    PointRead. Only the extent and index are abstracted to ranks at this
    proof point. Both operations still resolve exactly the same backing. -/
theorem bound_read (cert : Certificate) (rows : List String) (site : Site)
    (h : bind cert rows site = true) :
    ∃ p, decodeProgram rows site.function = some p ∧
      ∀ (s : State), Reach (Start p) (Edge p) site.pc s →
        ∀ (a : PointRead.Address) (extent k : Word) (cut : Nat) (r i : Rank),
          s.get site.descriptor = some (.slice r) →
          s.get site.index = some (.num (.rank i) .plain) →
          r.represents cut extent.toNat → i.represents cut k.toNat →
          ∀ heap now, PointRead.checkedRead heap now a extent k =
            PointRead.backingRead heap now a k := by
  obtain ⟨_,_,p,hp,m,ok⟩ := bound cert rows site h
  refine ⟨p,hp,?_⟩
  intro s visit a extent k cut r i desc ix hr hi heap now
  have sf := safe_reachable ok visit
  have access : ∃ d, p.code[site.pc]? = some (.op (.readSlice d site.descriptor site.index)) := by
    unfold siteMatches at m
    have code := (Bool.and_eq_true_iff.mp m).2
    split at code <;> try contradiction
    rename_i d base index row
    have ids := Bool.and_eq_true_iff.mp code
    have b : base = site.descriptor := of_decide_eq_true ids.1
    have j : index = site.index := of_decide_eq_true ids.2
    exact ⟨d,by simpa [b,j] using row⟩
  obtain ⟨d,hd⟩ := access
  have bound := slice_bound (by simpa [safe,hd] using sf) desc ix hr hi
  exact if_pos bound

#print axioms bound
#print axioms bound_reached
#print axioms bound_read
end Vva.PointBinding
