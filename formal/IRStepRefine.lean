import IRStepConcrete

/-! The abstraction is a projection, not a per-program path witness.
    All of the slot primitives commute with the projection. -/
namespace Vva.IRStepConcrete
open IRStep

@[simp] theorem eraseSlots_set (mode cut xs i v) :
    eraseSlots mode cut (xs.set i v) =
      (eraseSlots mode cut xs).set i (v.map (eraseVal mode cut)) := by
  simp [eraseSlots,List.map_set]

@[simp] theorem erase_get (mode cut s a) :
    (erase mode cut s).get a = (s.get a).map (eraseVal mode cut) := by
  simp only [IRStep.State.get, Concrete.get, erase, eraseSlots, List.getElem?_map]
  cases h : s.slots[a]? <;> simp [Option.join]

theorem erase_read {mode cut s a v} (h : s.get a = some v) :
    (erase mode cut s).get a = some (eraseVal mode cut v) := by simp [h]

theorem erase_empty {mode cut s a} (h : s.get a = none) :
    (erase mode cut s).get a = none := by simp [h]

theorem erase_vacant {mode cut xs d} (h : vacant xs d = true) :
    (eraseSlots mode cut xs)[d]? = some none := by
  unfold vacant at h
  simp only [eraseSlots,List.getElem?_map]
  cases hxs : xs[d]? with
  | none => simp [hxs] at h
  | some v => cases v <;> simp_all

theorem erase_take {mode cut xs a ys} (h : take xs a = some ys) :
    IRStep.consume (eraseSlots mode cut xs) a = some (eraseSlots mode cut ys) := by
  unfold take at h
  unfold IRStep.consume
  simp only [eraseSlots,List.getElem?_map]
  cases hg : xs[a]? with
  | none => simp [hg,Option.join] at h
  | some v =>
    cases v with
    | none => simp [hg,Option.join] at h
    | some v =>
      simp [hg,Option.join] at h
      subst ys
      simp [hg,Option.join,List.map_set]

theorem erase_takeTwo {mode cut xs a b ys} (h : takeTwo xs a b = some ys) :
    IRStep.consumes (eraseSlots mode cut xs) [a,b] = some (eraseSlots mode cut ys) := by
  unfold takeTwo at h
  cases ht : take xs a with
  | none => simp [ht] at h
  | some zs =>
    have hb : take zs b = some ys := by simpa [ht] using h
    simp [IRStep.consumes,List.foldlM_cons,erase_take (mode:=mode) (cut:=cut) ht,
      erase_take (mode:=mode) (cut:=cut) hb]

theorem put_vacant {xs d v ys} (h : put xs d v = some ys) :
    vacant xs d = true := by
  unfold put at h
  split at h <;> simp_all

theorem erase_put {mode cut xs d v ys} (h : put xs d v = some ys) :
    IRStep.put (eraseSlots mode cut xs) d (eraseVal mode cut v) =
      some (eraseSlots mode cut ys) := by
  have hv := put_vacant h
  simp [put,hv] at h
  subst ys
  simp [IRStep.put,guard,erase_vacant (mode:=mode) (cut:=cut) hv]

@[simp] theorem erase_isVector (mode cut v) :
    (eraseVal mode cut v == .vector) = isVector v := by cases v <;> rfl

@[simp] theorem erase_isVector_prop (mode cut v) :
    eraseVal mode cut v = .vector ↔ isVector v = true := by
  cases v <;> simp [eraseVal,isVector]

theorem erase_loanOf (mode cut base only v) :
    IRStep.loanOf base only (v.map (eraseVal mode cut)) = loanOf base only v := by
  cases v with
  | none => rfl
  | some v => cases v <;> rfl

@[simp] theorem erase_anyLoan (mode cut xs base only) :
    (eraseSlots mode cut xs).any (IRStep.loanOf base only) =
      xs.any (loanOf base only) := by
  simp only [eraseSlots,List.any_map]
  congr 1
  funext v
  exact erase_loanOf mode cut base only v

@[simp] theorem erase_hasLoan (mode cut s a) :
    IRStep.hasLoan (erase mode cut s) a = hasLoan s a := by
  simp [IRStep.hasLoan,hasLoan,erase]

@[simp] theorem erase_hasExclusive (mode cut s a) :
    IRStep.hasExclusive (erase mode cut s) a = hasExclusive s a := by
  simp [IRStep.hasExclusive,hasExclusive,erase]

@[simp] theorem erase_invalidate (mode cut xs a) :
    eraseSlots mode cut (invalidate xs a) = IRStep.invalidate (eraseSlots mode cut xs) a := by
  simp only [eraseSlots,invalidate,IRStep.invalidate,List.map_map]
  congr 1
  funext v
  cases v with
  | none => rfl
  | some v =>
    cases v <;> try rfl
    rename_i ty w tag
    cases tag <;> try rfl
    simp only [Function.comp_apply,Option.map_some,eraseVal]
    split <;> simp_all [eraseVal]

@[simp] theorem erase_movedSlots (mode cut xs a v) :
    eraseSlots mode cut (movedSlots xs a v) =
      if eraseVal mode cut v == .vector then IRStep.invalidate (eraseSlots mode cut xs) a
      else eraseSlots mode cut xs := by
  simp only [movedSlots,erase_isVector]
  split <;> simp

@[simp] theorem erase_allEmpty (mode cut xs) :
    (eraseSlots mode cut xs).all Option.isNone = xs.all Option.isNone := by
  simp only [eraseSlots,List.all_map]
  congr 1
  funext v
  cases v <;> rfl

theorem outputs_eq {pc xs d vs} (h : xs[d]? = some (none : Option IRStep.Value)) :
    IRStep.outputs pc xs d vs =
      some (vs.map fun v => IRStep.normal pc (xs.set d (some v))) := by
  have pe (v : IRStep.Value) : IRStep.put xs d v = some (xs.set d (some v)) := by
    simp [IRStep.put,guard,h]
  induction vs with
  | nil => rfl
  | cons v rest ih =>
    simp [IRStep.outputs,pe] at ih
    simp [IRStep.outputs,List.mapM_cons,pe,ih]

def Has (ts : Option (List IRStep.Transition)) (t : IRStep.Transition) : Prop :=
  ∃ xs, ts = some xs ∧ t ∈ xs

theorem outputs_has {mode cut pc xs d v ys vs}
    (out : put xs d v = some ys) (mem : eraseVal mode cut v ∈ vs) :
    Has (IRStep.outputs pc (eraseSlots mode cut xs) d vs)
      (IRStep.normal pc (eraseSlots mode cut ys)) := by
  have hv := put_vacant out
  have eq := outputs_eq (pc:=pc) (vs:=vs) (erase_vacant (mode:=mode) (cut:=cut) hv)
  refine ⟨_,eq,?_⟩
  simp [put,hv] at out
  subst ys
  rw [eraseSlots_set]
  exact List.mem_map.mpr ⟨eraseVal mode cut v,mem,rfl⟩

theorem outputs_one {mode cut pc xs d v ys}
    (out : put xs d v = some ys) :
    IRStep.outputs pc (eraseSlots mode cut xs) d [eraseVal mode cut v] =
      some [IRStep.normal pc (eraseSlots mode cut ys)] := by
  simp [IRStep.outputs,List.mapM_cons,erase_put out]

theorem has_one (t : IRStep.Transition) : Has (some [t]) t := ⟨_,rfl,by simp⟩

theorem has_append_left {xs ys t} (h : t ∈ xs) : Has (some (xs ++ ys)) t :=
  ⟨_,rfl,List.mem_append_left ys h⟩

theorem has_append_right {xs ys t} (h : t ∈ ys) : Has (some (xs ++ ys)) t :=
  ⟨_,rfl,List.mem_append_right xs h⟩

theorem entry_refines {p cut pc s} (h : Start p cut pc s) :
    IRStep.Start p pc (erase p.mode cut s) := by
  obtain ⟨rfl,h⟩ := h
  refine ⟨rfl,?_⟩
  cases h with
  | point desc count mode fixed contract storage permission =>
    subst cut
    simpa [erase,entrySlots,eraseSlots,eraseVal,eraseNumber,mode,List.map_set] using
      (IRStep.point_entry_sound (p:=p) mode contract)
  | vector mode =>
    simp [erase,entrySlots,eraseSlots,IRStep.entries,mode]


theorem entry_related {p cut pc s} (h : Start p cut pc s) :
    ∃ a, IRStep.Start p pc a ∧ Refines p cut s a :=
  ⟨erase p.mode cut s,entry_refines h,rfl⟩

@[simp] theorem erase_slots (mode cut s) :
    (erase mode cut s).slots = eraseSlots mode cut s.slots := rfl

@[simp] theorem erase_contents (mode cut s) :
    (erase mode cut s).contents = s.backing.map (fun b => b.words.map BitVec.toNat) := rfl

@[simp] theorem erase_created (mode cut s) :
    (erase mode cut s).created = s.created := rfl

theorem number_mem {p : Program} {d cut decl w}
    (hd : p.locals[d]? = some decl) :
    eraseNumber p.mode cut decl.ty w ∈ numbers p d w.toNat := by
  cases hm : p.mode with
  | vector => simp [eraseNumber,numbers,hm]
  | point =>
    by_cases ht : decl.ty = .usize
    · simp [eraseNumber,numbers,hm,hd,ht,Rank.choices]
      cases rankOf cut w.toNat <;> simp
    · simp [eraseNumber,numbers,hm,hd,ht]

theorem arithmetic_normal {p : Program} {d cut op decl x y}
    (hd : p.locals[d]? = some decl)
    (fits : inWord decl.ty (mathArith op (wordInt decl.ty x) (wordInt decl.ty y)) = true) :
    ∃ ns mayTrap, arithmetic p d op (eraseNumber p.mode cut decl.ty x)
        (eraseNumber p.mode cut decl.ty y) = some (ns,mayTrap) ∧
      eraseNumber p.mode cut decl.ty
        (BitVec.ofInt 64 (mathArith op (wordInt decl.ty x) (wordInt decl.ty y))) ∈ ns := by
  cases hm : p.mode with
  | vector =>
    refine ⟨[.exact (BitVec.ofInt 64 (mathArith op (wordInt decl.ty x) (wordInt decl.ty y))).toNat],false,?_,?_⟩
    · simp [arithmetic,eraseNumber,hm,hd,checkedWord,fits]
    · simp [eraseNumber,hm]
  | point =>
    let w := BitVec.ofInt 64 (mathArith op (wordInt decl.ty x) (wordInt decl.ty y))
    by_cases ht : decl.ty = .usize
    · refine ⟨numbers p d 0,true,?_,?_⟩
      · simp [arithmetic,eraseNumber,hm,hd,ht]
      · simpa [numbers,hm,w] using (number_mem (cut:=cut) (w:=w) hd)
    · exact ⟨numbers p d 0,true,by simp [arithmetic,eraseNumber,hm,hd,ht],
        by simp [eraseNumber,numbers,hm,hd,ht]⟩

theorem arithmetic_trap {p : Program} {d cut op decl x y}
    (hd : p.locals[d]? = some decl)
    (fails : inWord decl.ty (mathArith op (wordInt decl.ty x) (wordInt decl.ty y)) = false) :
    ∃ ns, arithmetic p d op (eraseNumber p.mode cut decl.ty x)
        (eraseNumber p.mode cut decl.ty y) = some (ns,true) := by
  cases hm : p.mode with
  | vector =>
    exact ⟨[],by simp [arithmetic,eraseNumber,hm,hd,checkedWord,fails]⟩
  | point =>
    by_cases ht : decl.ty = .usize <;>
      exact ⟨numbers p d 0,by simp [arithmetic,eraseNumber,hm,hd,ht]⟩

theorem comparison_cover (mode : Mode) (cut : Nat) (ty : Ty)
    (op : Comparison) (x y : Word) :
    compareWord ty op x y ∈
      compareTyped ty op (eraseNumber mode cut ty x) (eraseNumber mode cut ty y) := by
  cases mode with
  | vector => simp [eraseNumber,compareTyped]
  | point =>
    by_cases ht : ty = .usize
    · subst ty
      simpa [eraseNumber,compareTyped,compareWord] using
        (compare_rank_sound op (rank_complete cut x.toNat) (rank_complete cut y.toNat))
    · simp only [eraseNumber,beq_eq_false_iff_ne.mpr ht,if_false,compareTyped,IRStep.compare]
      cases compareWord ty op x y <;> simp

theorem slice_compare (cut : Nat) (k extent : Word) :
    (compare .lt (.rank (rankOf cut k.toNat)) (.rank (rankOf cut extent.toNat))).contains
      (decide (k.toNat < extent.toNat)) = true :=
  List.contains_iff_mem.mpr (compare_rank_sound .lt (rank_complete cut k.toNat)
    (rank_complete cut extent.toNat))

def Cut.project (mode : Mode) (cut : Nat) (t : Cut) : IRStep.Transition :=
  ⟨t.kind,t.target,eraseSlots mode cut t.post.slots,t.delta⟩

@[simp] theorem project_normal (mode cut pc s xs) :
    (normal pc s xs).project mode cut = IRStep.normal pc (eraseSlots mode cut xs) := rfl

@[simp] theorem project_trap (mode cut p pc s why delta) :
    (trapped p pc s why delta).project mode cut =
      IRStep.trap p pc (erase mode cut s) delta := rfl

theorem has_extend {ts : Option (List IRStep.Transition)} {t}
    (h : Has ts t) (extra : List IRStep.Transition) :
    Has (do let xs ← ts; return xs ++ extra) t := by
  obtain ⟨xs,rfl,mem⟩ := h
  exact has_append_left mem

theorem has_right {ts : Option (List IRStep.Transition)} {xs extra t}
    (h : ts = some xs) (mem : t ∈ extra) :
    Has (do let ys ← ts; return ys ++ extra) t := by
  subst ts
  exact has_append_right mem

theorem exactIndex_erase {cut s ix w tag} (h : s.get ix = some (.word .usize w tag)) :
    IRStep.exactIndex (erase .vector cut s) ix = some (w.toNat,tag) := by
  simp [IRStep.exactIndex,erase_get,h,eraseVal,eraseNumber]

/-- Each case is a concrete instruction rule, independent of the worklist,
    verification predicate, fixture PC or existing abstract successor list. -/
theorem executes_refines {p pc s row c} (h : Executes p pc s row c) (cut : Nat) :
    Has (IRStep.instrNext p pc (erase p.mode cut s) row) (c.project p.mode cut) := by
  cases h with
  | @literal d n decl ys hd scalar out =>
    simp only [IRStep.instrNext,IRStep.opNext,erase_slots,project_normal]
    apply outputs_has out
    exact List.mem_map.mpr ⟨_,number_mem (cut:=cut) hd,rfl⟩
  | @unit d ys out =>
    simpa [IRStep.instrNext,IRStep.opNext,eraseVal] using
      (outputs_has (pc:=pc) (mode:=p.mode) (cut:=cut) out (vs:=[.unit]) (by simp [eraseVal]))
  | @copy d a v ys read copyable perm out =>
    simpa [IRStep.instrNext,IRStep.opNext,read,perm,guard] using
      (outputs_has (pc:=pc) (mode:=p.mode) (cut:=cut) out (vs:=[eraseVal p.mode cut v]) (by simp))
  | @moveInit d a assign v xs ys decl srcPerm dstPerm read consumed hd typed empty out =>
    have et := erase_take (mode:=p.mode) (cut:=cut) consumed
    have eo := outputs_has (pc:=pc) (mode:=p.mode) (cut:=cut) out
      (vs:=[eraseVal p.mode cut v]) (by simp)
    cases assign
    · simpa [IRStep.instrNext,IRStep.opNext,read,srcPerm,dstPerm,hd,et,guard] using eo
    · have dead : s.get d = none := by simpa using empty
      simpa [IRStep.instrNext,IRStep.opNext,read,srcPerm,dstPerm,hd,dead,et,guard] using eo
  | @assign d a v old xs decl srcPerm dstPerm read consumed hd typed oldTyped live mutable writable =>
    have et := erase_take (mode:=p.mode) (cut:=cut) consumed
    simp [IRStep.instrNext,IRStep.opNext,read,srcPerm,dstPerm,hd,live,
      mutable,writable,et,guard,Has,IRStep.normal]
  | @drop a v xs read perm consumed =>
    have et := erase_take (mode:=p.mode) (cut:=cut) consumed
    simp [IRStep.instrNext,IRStep.opNext,read,perm,et,guard,Has,Cut.project,discard,IRStep.normal]
  | @arith d a b op decl x y sx sy xs ys hd scalar left right consumed fits out =>
    obtain ⟨ns,mayTrap,ha,mem⟩ := arithmetic_normal (cut:=cut) hd fits
    have et := erase_takeTwo (mode:=p.mode) (cut:=cut) consumed
    have eo := outputs_has (pc:=pc) (mode:=p.mode) (cut:=cut) out
      (vs:=ns.map (fun n => .num n (sx.combine sy))) (List.mem_map.mpr ⟨_,mem,rfl⟩)
    simpa [IRStep.instrNext,IRStep.opNext,left,right,eraseVal,et,ha] using
      (has_extend eo (if mayTrap then [IRStep.trap p pc (erase p.mode cut s)] else []))
  | @arithTrap d a b op decl x y sx sy xs hd scalar left right consumed empty fails =>
    obtain ⟨ns,ha⟩ := arithmetic_trap (cut:=cut) hd fails
    have et := erase_takeTwo (mode:=p.mode) (cut:=cut) consumed
    have eo := outputs_eq (pc:=pc) (vs:=ns.map (fun n => .num n (sx.combine sy)))
      (erase_vacant (mode:=p.mode) (cut:=cut) empty)
    simpa [IRStep.instrNext,IRStep.opNext,left,right,eraseVal,et,ha] using
      (has_right eo (extra:=[IRStep.trap p pc (erase p.mode cut s)]) (by simp))
  | @cmp d a b op decl x y sx sy xs ys ha scalar left right consumed out =>
    have et := erase_takeTwo (mode:=p.mode) (cut:=cut) consumed
    have eo := outputs_has (pc:=pc) (mode:=p.mode) (cut:=cut) out
      (vs:=(compareTyped decl.ty op (eraseNumber p.mode cut decl.ty x)
        (eraseNumber p.mode cut decl.ty y)).map .flag)
      (List.mem_map.mpr ⟨_,comparison_cover p.mode cut decl.ty op x y,rfl⟩)
    simpa [IRStep.instrNext,IRStep.opNext,left,right,eraseVal,et,ha] using eo
  | @not d a b xs ys read consumed out =>
    have et := erase_take (mode:=p.mode) (cut:=cut) consumed
    simpa [IRStep.instrNext,IRStep.opNext,read,eraseVal,et] using
      (outputs_has (pc:=pc) (mode:=p.mode) (cut:=cut) out (vs:=[.flag (!b)]) (by simp [eraseVal]))
  | @readSlice d base ix desc k w ys mode read index inside element out =>
    have yes := slice_compare cut k desc.extent
    simp [inside] at yes
    have eo := outputs_has (pc:=pc) (mode:=p.mode) (cut:=cut) out
      (vs:=[.num .opaque .plain]) (by simp [eraseVal,eraseNumber,mode])
    simpa [IRStep.instrNext,IRStep.opNext,read,index,eraseVal,eraseNumber,mode,yes] using
      (has_extend eo (if (compare .lt (.rank (rankOf cut k.toNat))
        (.rank (rankOf cut desc.extent.toNat))).contains false
        then [IRStep.trap p pc (erase p.mode cut s)] else []))
  | @sliceTrap d base ix desc k mode read index outside empty =>
    have no := slice_compare cut k desc.extent
    simp [Nat.not_lt.mpr outside] at no
    let outcomes := compare .lt (.rank (rankOf cut k.toNat)) (.rank (rankOf cut desc.extent.toNat))
    by_cases yes : outcomes.contains true = true
    · have eo := outputs_eq (pc:=pc) (vs:=[.num .opaque .plain])
        (erase_vacant (mode:=p.mode) (cut:=cut) empty)
      have yes' : true ∈ outcomes := List.contains_iff_mem.mp yes
      simpa [IRStep.instrNext,IRStep.opNext,read,index,eraseVal,eraseNumber,mode,show true ∈ compare .lt (.rank (rankOf cut k.toNat)) (.rank (rankOf cut desc.extent.toNat)) from yes',no] using
        (has_right eo (t:=IRStep.trap p pc (erase p.mode cut s)) (extra:=[IRStep.trap p pc (erase p.mode cut s)]) (by simp))
    · have yes' : (compare .lt (.rank (rankOf cut k.toNat))
        (.rank (rankOf cut desc.extent.toNat))).contains true = false := Bool.eq_false_iff.mpr yes
      have notYes : true ∉ outcomes := fun h => yes (List.contains_iff_mem.mpr h)
      simp [IRStep.instrNext,IRStep.opNext,read,index,eraseVal,eraseNumber,mode,
        show true ∉ compare .lt (.rank (rankOf cut k.toNat)) (.rank (rankOf cut desc.extent.toNat)) from notYes,no,Has]
  | @newVec d ys mode fresh unowned out =>
    have eo := erase_put (mode:=p.mode) (cut:=cut) out
    simp [IRStep.instrNext,IRStep.opNext,fresh,unowned,guard,eraseVal] at eo ⊢
    simp [eo,Has,Cut.project,IRStep.normal]
  | @item d a w tag xs ys mode read consumed out =>
    have et := erase_take (mode:=Mode.vector) (cut:=cut) consumed
    simpa [IRStep.instrNext,IRStep.opNext,read,mode,eraseVal,eraseNumber,et] using
      (outputs_has (pc:=pc) (mode:=p.mode) (cut:=cut) out (vs:=[.item w.toNat]) (by simp [eraseVal]))
  | @borrow d base exclusive backing ys mode read perm back out =>
    have eo := outputs_has (pc:=pc) (mode:=p.mode) (cut:=cut) out
      (vs:=[.loan base exclusive none backing.words.length]) (by simp [eraseVal])
    simpa [IRStep.instrNext,IRStep.opNext,read,perm,back,eraseVal,guard] using eo
  | @borrowIndex d base ix backing k tag ys mode read perm back index inside out =>
    have ei := exactIndex_erase (cut:=cut) index
    have eo := outputs_has (pc:=pc) (mode:=p.mode) (cut:=cut) out
      (vs:=[.loan base false (some k.toNat) backing.words.length]) (by simp [eraseVal])
    simpa [IRStep.instrNext,IRStep.opNext,read,perm,back,eraseVal,guard,mode,ei,
      Nat.not_le.mpr inside] using eo
  | @borrowTrap d base ix backing k tag mode read perm back index outside =>
    have ei := exactIndex_erase (cut:=cut) index
    simp [IRStep.instrNext,IRStep.opNext,read,perm,back,eraseVal,guard,mode,ei,outside,Has]
  | @len d a base backing xs ys mode read owner back fits consumed out =>
    have et := erase_take (mode:=p.mode) (cut:=cut) consumed
    have eo := outputs_has (pc:=pc) (mode:=p.mode) (cut:=cut) out
      (vs:=[.num (.exact backing.words.length) (.seen base backing.words.length)])
      (by simp [eraseVal,eraseNumber,mode,BitVec.toNat_ofNat,Nat.mod_eq_of_lt fits])
    simpa [IRStep.instrNext,IRStep.opNext,read,owner,back,eraseVal,guard,et] using eo
  | @push d a b base backing w xs ys address mode recv item owner back consumed perm out =>
    have et := erase_takeTwo (mode:=p.mode) (cut:=cut) consumed
    have eo := erase_put (mode:=p.mode) (cut:=cut) out
    have ep : (eraseSlots p.mode cut xs).any (IRStep.loanOf base false) = false := by simpa using perm
    have ep' : ∀ v ∈ eraseSlots p.mode cut xs, IRStep.loanOf base false v = false := by
      intro v hv
      exact Bool.eq_false_iff.mpr (List.any_eq_false.mp ep v hv)
    simp [eraseVal] at eo
    simp [IRStep.instrNext,IRStep.opNext,recv,item,owner,back,eraseVal,guard,et,ep',eo,
      Has,Cut.project,IRStep.normal]
    rw [if_pos ep']
    simp
  | @pushTrap d a b base backing w xs mode recv item owner back consumed perm empty full =>
    have et := erase_takeTwo (mode:=p.mode) (cut:=cut) consumed
    have eo := erase_vacant (mode:=p.mode) (cut:=cut) empty
    have alloc : allocationNeeded backing.words.length = true := by
      exact beq_iff_eq.mpr full
    have ep : (eraseSlots p.mode cut xs).any (IRStep.loanOf base false) = false := by simpa using perm
    have ep' : ∀ v ∈ eraseSlots p.mode cut xs, IRStep.loanOf base false v = false := by
      intro v hv
      exact Bool.eq_false_iff.mpr (List.any_eq_false.mp ep v hv)
    simp [IRStep.instrNext,IRStep.opNext,recv,item,owner,back,eraseVal,guard,et,ep',
      IRStep.put,eo,alloc,Has]
    rw [if_pos ep']
    simp
  | @readVec d base ix backing k tag w ys mode read perm back index element out =>
    have ei := exactIndex_erase (cut:=cut) index
    have eo := outputs_has (pc:=pc) (mode:=p.mode) (cut:=cut) out
      (vs:=[.num (.exact w.toNat) .plain]) (by simp [eraseVal,eraseNumber,mode])
    simpa [IRStep.instrNext,IRStep.opNext,read,perm,back,eraseVal,guard,mode,ei,
      List.getElem?_map,element] using eo
  | @vecTrap d base ix backing k tag mode read perm back index outside =>
    have ei := exactIndex_erase (cut:=cut) index
    simp [IRStep.instrNext,IRStep.opNext,read,perm,back,eraseVal,guard,mode,ei,
      List.getElem?_map,outside,Has]
  | @readLoan d a base backing i w ys mode read owner back element out =>
    have eo := outputs_has (pc:=pc) (mode:=p.mode) (cut:=cut) out
      (vs:=[.num (.exact w.toNat) .plain]) (by simp [eraseVal,eraseNumber,mode])
    simpa [IRStep.instrNext,IRStep.opNext,read,owner,back,eraseVal,guard,mode,
      List.getElem?_map,element] using eo
  | @branch a yes no b xs read consumed =>
    have et := erase_take (mode:=p.mode) (cut:=cut) consumed
    simp [IRStep.instrNext,read,eraseVal,et,Has,Cut.project]
  | @jump kind q =>
    simp [IRStep.instrNext,Has,Cut.project]
  | @ret a w tag xs read consumed empty released =>
    have et := erase_take (mode:=p.mode) (cut:=cut) consumed
    have ee : (eraseSlots p.mode cut xs).all Option.isNone = true := by simpa using empty
    have ee' : ∀ v ∈ eraseSlots p.mode cut xs, v = none := by
      intro v hv
      have h := List.all_eq_true.mp ee v hv
      cases v <;> simp_all
    simp [IRStep.instrNext,read,eraseVal,et,ee',released,guard,Has,Cut.project]
    rw [if_pos ee']
    simp

/-- Delta effects and slot effects agree, including terminal failure
    observations, after each concrete instruction. -/
theorem apply_refines {p pc s row c} (h : Executes p pc s row c) (cut : Nat) :
    (c.project p.mode cut).apply (erase p.mode cut s) = erase p.mode cut c.post := by
  cases h <;> simp [Cut.project,IRStep.Transition.apply,erase,normal,trapped,discard,
    Backing.append,List.map_append, *]
  case drop =>
    rename_i a v xs read perm consumed
    cases hv : isVector v <;> simp [hv]

theorem step_refines {p cut pc s a c}
    (related : Refines p cut s a) (step : Step p pc s c) :
    ∃ t, IRStep.Step p pc a t ∧ t.kind = c.kind ∧ t.target = c.target ∧
      t.delta = c.delta ∧ Refines p cut c.post (t.apply a) := by
  change a = erase p.mode cut s at related
  subst a
  obtain ⟨_,row,code,ran⟩ := step
  obtain ⟨inside,_⟩ := List.getElem?_eq_some_iff.mp code
  obtain ⟨ts,eq,mem⟩ := executes_refines ran cut
  refine ⟨c.project p.mode cut,⟨ts,?_,mem⟩,rfl,rfl,rfl,apply_refines ran cut⟩
  simpa [IRStep.successors,Nat.not_le.mpr inside,code] using eq

theorem reachable_refines {p cut pc s}
    (path : PointFacts.Reach (Start p cut) (Edge p) pc s) :
    PointFacts.Reach (IRStep.Start p) (IRStep.Edge p) pc (erase p.mode cut s) := by
  induction path with
  | entry h => exact .entry (entry_refines h)
  | step before edge ih =>
    obtain ⟨c,h,rfl,rfl⟩ := edge
    obtain ⟨t,ran,_,target,_,post⟩ := step_refines (cut:=cut) rfl h
    exact .step ih ⟨t,ran,target.symm,post.symm⟩

#print axioms entry_refines
#print axioms entry_related
#print axioms executes_refines
#print axioms apply_refines
#print axioms step_refines
#print axioms reachable_refines
/-- Range checking precedes the conversion: successful arithmetic is
    the mathematical result, never a wrapped surrogate. -/
theorem word_result_exact {ty : Ty} {n : Int} (fits : inWord ty n = true) :
    wordInt ty (BitVec.ofInt 64 n) = n := by
  by_cases ht : ty = .i64
  · subst ty
    simp [inWord] at fits
    change (BitVec.ofInt 64 n).toInt = n
    rw [BitVec.toInt_ofInt]
    apply Int.bmod_eq_self_of_le
    · change -(9223372036854775808 : Int) ≤ n
      exact fits.1
    · change n < (9223372036854775808 : Int)
      exact fits.2
  · simp [inWord,ht] at fits
    rw [wordInt, if_neg (by simpa using ht), BitVec.toNat_ofInt]
    rw [Int.emod_eq_of_lt fits.1 (by exact fits.2)]
    exact Int.toNat_of_nonneg fits.1

theorem checked_word_exact {ty op x y w}
    (h : checkedWord ty op x y = some w) :
    wordInt ty w = mathArith op (wordInt ty x) (wordInt ty y) := by
  dsimp only [checkedWord] at h
  split at h
  · cases h
    exact word_result_exact (by assumption)
  · contradiction

theorem checked_word_trap_iff (ty : Ty) (op : Arith) (x y : Word) :
    checkedWord ty op x y = none ↔
      inWord ty (mathArith op (wordInt ty x) (wordInt ty y)) = false := by
  dsimp only [checkedWord]
  split <;> simp_all

#print axioms word_result_exact
#print axioms checked_word_exact
#print axioms checked_word_trap_iff
end Vva.IRStepConcrete
