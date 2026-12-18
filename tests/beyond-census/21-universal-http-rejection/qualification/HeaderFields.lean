import HeaderExit

namespace HeaderMemory
open Vva.HttpRejection Vva.HttpRejection.HeaderFrame
open FieldExecution Physical HeapTrace ByteRegion PoolLayout
open RawPrefix CoveredFields CutHistory
open FieldProgress (contents)

def Slice (c : Context) (m : BytesMem) (p : Nat) (xs : Bytes) :=
  Readable m p xs ∧ (memberSpan p xs).within c.request

theorem Slice.split (h : Slice c m p (x ++ y)) :
    Slice c m p x ∧ Slice c m (p+x.length) y := by
  have sub := h.2
  simp only [memberSpan,Span.within,Span.stop,List.length_append] at sub
  refine ⟨⟨?_,by simp [memberSpan,Span.within,Span.stop]; omega⟩,?_,
    by simp [memberSpan,Span.within,Span.stop]; omega⟩
  · intro i hi
    have read := h.1 i (by simp; omega)
    rw [List.getElem_append_left hi] at read
    exact read
  · intro i hi
    have read := h.1 (x.length+i) (by simp [hi])
    rw [List.getElem_append_right (Nat.le_add_right ..)] at read
    simpa [Nat.add_assoc,Nat.add_sub_cancel_left] using read

theorem Slice.keep (h : Slice c m p xs) (safe : Safe c ops) :
    Slice c (FieldExecution.run m ops) p xs :=
  ⟨borrowedBytes m ops (fun e mem => (subframe h.2 (safe e mem).1.symm).symm) h.1,h.2⟩

theorem Slice.tail (h : Slice c m p (line ++ crlf ++ xs)) :
    Slice c m (p+line.length+2) xs := by
  simpa only [List.length_append,crlf,List.length_cons,List.length_nil,Nat.add_assoc] using h.split.2

theorem Slice.value {f : Field} {tail : Bytes} (rd : Slice c m p (f.line ++ crlf ++ tail)) (l h : Nat) :
    Slice c m (p+(f.name ++ [58]).length+(f.value.take l).length) (contents f.value l h) := by
  have val : Slice c m (p+(f.name ++ [58]).length) f.value := rd.split.1.split.1.split.2
  have first : Slice c m _ (f.value.drop l) :=
    (Slice.split (x:=f.value.take l) (y:=f.value.drop l) (by rw [List.take_append_drop]; exact val)).2
  exact (Slice.split (x:=contents f.value l h) (y:=(f.value.drop l).drop (h-l))
    (by unfold contents; rw [List.take_append_drop]; exact first)).1

theorem descriptorLocal (c : Context) (k : TextPrefix.Kind) (v : Physical.Vector) :
    Local c (descriptor c.origin k v) := by
  intro e he
  simp only [descriptor,List.mem_cons,List.not_mem_nil,or_false] at he
  rcases he with rfl|rfl|rfl|rfl <;> cases k <;>
    simp [span,store,relativeSlot,Span.within,Context.stack,Span.stop] <;> omega

theorem flagsLocal (c : Context) (f : Framing.ConnectionFlags) : Local c (setFlags c.origin f) := by
  intro e he
  simp only [setFlags,List.mem_cons,List.not_mem_nil,or_false] at he
  rcases he with rfl|rfl <;> simp [span,store,Span.within,Context.stack,Span.stop] <;> omega

/-- The memory trace exposes the source loads, each full-capacity resize
    and the temporary release separately from the owner-slot replay. -/
inductive Effects (rt : Runtime c) : Mem → List Edit → Mem → Prop where
  | localStores : Local c ops → Effects rt s ops (s.edit ops)
  | copy : Copy rt p xs 0 s ⟨[],0,none⟩ ops t v → Effects rt s ops t
  | drop {s t : Mem} : PhysicalRelease.release ⟨s.heap,s.bytes⟩ p = some ⟨t.heap,t.bytes⟩ →
      Effects rt s (releaseEdits s b) t
  | seq : Effects rt s xs u → Effects rt u ys t → Effects rt s (xs ++ ys) t

def Finishes (rt : Runtime c) (bs : Banks) (s : Mem) (pr : Words)
    (f : Framing.ConnectionFlags) (stop : Stop) :=
  ∃ events, ∃ u : Mem, ∃ final words ops,
    Fields c.origin events (s.state bs pr) s.bytes f (u.state final words) u.bytes stop.flags ops ∧
    Effects rt s ops u ∧ Safe c ops ∧ Plan (ownerView bs) events stop.owners ∧
    Good c final u ∧ ResultCopy.resultHeader u.bytes (c.origin+8+9920-sourceOffset stop.cause) 400

theorem terminal (rt : Runtime c) (away : Apart c c.stack) (g : Good c bs s) (why : Cause) :
    Finishes rt bs s pr f ⟨why,ownerView bs,f⟩ := by
  have loc := errLocal c why
  have after := g.localEdit loc
  have act : Action c.origin .pass (s.state bs pr) s.bytes f ((s.edit (err c.origin why)).state bs pr)
      (s.edit (err c.origin why)).bytes f (err c.origin why) :=
    .pass g.valid after.valid (errLoc _ _ _)
  exact ⟨_,_,_,_,_,.cons act .nil,.localStores loc,loc.safe away,.pass .endAt,after,errTag _ _⟩

theorem duplicate (rt : Runtime c) (away : Apart c c.stack) (g : Good c bs s)
    (had : ownerView bs k = some old) :
    Finishes rt bs s pr f ⟨.duplicate k,ownerView bs,f⟩ := by
  have loc := errLocal c (.duplicate k)
  have after := g.localEdit loc
  have act : Action c.origin (.duplicate k) (s.state bs pr) s.bytes f
      ((s.edit (err c.origin (.duplicate k))).state bs pr)
      (s.edit (err c.origin (.duplicate k))).bytes f (err c.origin (.duplicate k)) :=
    .duplicate g.valid after.valid (errLoc _ _ _)
  exact ⟨_,_,_,_,_,.cons act .nil,.localStores loc,loc.safe away,.duplicate had,after,errTag _ _⟩

theorem beforePass {c : Context} {s u : Mem} {rt : Runtime c} (a : Action c.origin .pass (s.state bs pr) s.bytes f (u.state bs pr) u.bytes g ops)
    (path : Effects rt s ops u) (safe : Safe c ops) (rest : Finishes rt bs u pr g stop) :
    Finishes rt bs s pr f stop := by
  obtain ⟨_,_,_,_,_,fields,ef,kept,plan,good,tag⟩ := rest
  exact ⟨_,_,_,_,_,.cons a fields,.seq path ef,safe.cat kept,.pass plan,good,tag⟩

theorem failed (rt : Runtime c) (away : Apart c c.stack) (tab : Apart c tableArea)
    (g : Good c bs s) (t : Temp c bs s v) (bad : LinkedUtf8.Runs .s0 v.bytes false)
    (vacant : ownerView bs k = none) :
    Finishes rt bs s pr f ⟨.conversionError k,ownerView bs,f⟩ := by
  obtain ⟨x,blk⟩ : ∃ x, v.block = some x := by
    cases eq : v.block with
    | some x => exact ⟨x,rfl⟩
    | none =>
      have cap := t.valid.2.2.2
      rw [eq] at cap
      have size := t.valid.2.1
      have empty : v.bytes = [] := List.eq_nil_of_length_eq_zero (by omega)
      rw [empty] at bad
      cases bad
  obtain ⟨drop,loc,safe,good⟩ := releaseTemp g t blk tab
  let why := Cause.conversionError k
  let ops := releaseEdits s x ++ err c.origin why
  let u := (released s x).edit (err c.origin why)
  have post := good.localEdit (errLocal c why)
  have endAt : u.bytes = FieldExecution.run s.bytes ops := by
    simp only [u,ops,Mem.edit,released,FieldExecution.run,List.foldl_append]
  have addr : Locations c.origin s.bytes ops := appendLocations loc (errLoc _ _ _)
  have act : Action c.origin (.failed k) (s.state bs pr) s.bytes f (u.state bs pr) u.bytes f ops := by
    have live : Valid bs (retire s.world x (payload (FieldExecution.run s.bytes ops))) := by
      rw [← endAt]; exact post.valid
    have a := Action.failed (pr:=pr) (k:=k) (f:=f) x (t.own blk)
      (fun _ _ hb => subframe (MappingLayout.logical _ _) (t.separate g blk hb)) g.valid live addr
    rw [← endAt] at a
    exact a
  have path : Effects rt s ops u := .seq (.drop (b:=x) drop) (.localStores (errLocal c why))
  refine ⟨_,u,bs,pr,ops,?_,path,safe.cat ((errLocal c why).safe away),.failed vacant,post,errTag _ _⟩
  simpa only [List.append_nil] using Fields.cons act .nil

theorem installed (rt : Runtime c) (away : Apart c c.stack) (g : Good c bs s) (t : Temp c bs s v)
    (vacant : ownerView bs k = none)
    (rest : Finishes rt (insert bs k v) (s.edit (descriptor c.origin k v))
      (Footprint.putWords pr (slot (outer c.origin) k) v) f stop) :
    Finishes rt bs s pr f stop := by
  have loc := descriptorLocal c k v
  have post := g.localEdit loc
  have vec := t.localEdit g loc
  have act := Action.install (k:=k) (pr:=pr) (f:=f) (o:=c.origin) (m:=s.bytes) (ops:=[]) v .nil
    g.valid post.valid vec.valid (fun b hb => MappedCapacity.sub (vec.mapped b hb)
      (MappingLayout.logical _ _)) vec.distinct post.image.history
  obtain ⟨_,_,_,_,_,fields,ef,kept,plan,good,tag⟩ := rest
  rw [inserted] at plan
  exact ⟨_,_,_,_,_,.cons act fields,.seq (.localStores loc) ef,(loc.safe away).cat kept,
    .install vacant plan,good,tag⟩

theorem copiedField {f : Field} {bytes : Bytes} (rt : Runtime c) (g : Good c bs s) (pr : Words) (flags : Framing.ConnectionFlags)
    (rd : Slice c s.bytes p (f.line ++ crlf ++ tail))
    (credit : rt.reserve s.heap s.region (f.line ++ crlf ++ tail).length)
    (path : OwnedConstructor.NativeCopy (contents f.value l h) 0 [] bytes) :
    ∃ ops, ∃ u : Mem, ∃ v, Action c.origin .pass (s.state bs pr) s.bytes flags (u.state bs pr) u.bytes flags ops ∧
      Effects rt s ops u ∧ Safe c ops ∧ Good c bs u ∧ Temp c bs u v ∧ v.bytes = bytes ∧
      Slice c u.bytes (p+f.line.length+2) tail ∧ rt.reserve u.heap u.region tail.length := by
  have src := rd.value l h
  obtain ⟨ops,u,v,step,addr,safe,post,temp,eq,res,mem⟩ :=
    copy (n:=tail.length) rt g Temp.empty path src.1 src.2
      (rt.weaken credit (by simp [contents,Field.line]; omega))
  refine ⟨ops,u,v,?_,.copy step,safe,post,temp,eq,mem.symm ▸ rd.tail.keep safe,res⟩
  have live : Valid bs (view u.heap u.epoch (FieldExecution.run s.bytes ops)) := by
    rw [← mem]; exact post.valid
  have a := Action.pass (pr:=pr) (f:=flags) g.valid live addr
  rw [← mem] at a
  exact a

/-- Induction follows the first terminating branch. Scalar advances have no
    projected writes. Owned fields copy only the trimmed range. Each recursive
    call uses the suffix at the address returned by the previous scan. -/
theorem executeFields (rt : Runtime c) (away : Apart c c.stack) (tab : Apart c tableArea)
    (path : AtCut flags p wire t e seen len owners stop)
    (g : Good c bs s) (pr : Words) (atEntry : owners = ownerView bs)
    (rd : Slice c s.bytes p wire) (credit : rt.reserve s.heap s.region wire.length) :
    Finishes rt bs s pr flags stop := by
  induction path generalizing bs s pr with
  | prior _ | shape _ _ _ | hostDuplicate _ _ | hostInvalid _ _ _ | lengthDuplicate _ _
  | lengthInvalid _ _ _ | connectionBad _ _ _ =>
    rw [atEntry]
    exact terminal rt away g _
  | field _ _ _ ih | host _ _ _ _ ih | length _ _ _ _ ih =>
    exact ih g pr atEntry rd.tail (rt.weaken credit (by simp; omega))
  | duplicate _ _ had =>
    rw [atEntry] at had ⊢
    exact duplicate rt away g had
  | @connection _ _ _ _ _ found conn _ _ _ _ _ _ _ _ _ _ ih =>
    let flags := MixedPrefix.mergeFlags conn found
    have loc := flagsLocal c flags
    have after := g.localEdit loc
    have act := Action.connection (pr:=pr) (f:=conn) (o:=c.origin) (m:=s.bytes) (ops:=[])
      found g.valid .nil after.valid
    exact beforePass act (.localStores loc) (loc.safe away)
      (ih after pr atEntry (rd.tail.keep (loc.safe away)) (rt.weaken credit (by simp; omega)))
  | @conversionError _ _ _ _ _ _ flags _ _ _ _ _ _ _ vacant conversion =>
    cases conversion with
    | release copied bad =>
      obtain ⟨_,_,_,pass,ef,safe,post,temp,eq,_,_⟩ := copiedField rt g pr flags rd credit copied
      rw [atEntry] at vacant ⊢
      rw [← eq] at bad
      exact beforePass pass ef safe (failed rt away tab post temp bad vacant)
  | @text _ _ _ _ _ _ flags _ _ _ _ k _ _ _ _ vacant conversion _ ih =>
    cases conversion with
    | install copied _ =>
      obtain ⟨_,u,v,pass,ef,safe,post,temp,eq,tail,res⟩ := copiedField rt g pr flags rd credit copied
      have loc := descriptorLocal c k v
      have next := post.localEdit loc
      have vec := temp.localEdit post loc
      have insertedGood : Good c (insert bs k v) (u.edit (descriptor c.origin k v)) :=
        ⟨next.image,next.geometry,next.table,insertValid next.valid vec.valid⟩
      rw [atEntry] at vacant
      apply beforePass pass ef safe
      apply installed rt away post temp vacant
      exact ih insertedGood _ (by rw [inserted,eq,atEntry]) (tail.keep (loc.safe away)) res

#print axioms executeFields
end HeaderMemory
