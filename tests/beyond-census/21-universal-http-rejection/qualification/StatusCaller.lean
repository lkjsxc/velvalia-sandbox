import HeaderCallReturn
import EntryBinding
namespace StatusCaller
open Vva.HttpRejection CallerStorage ParserBoundary CallerReturn PoolLayout PoolInstall
open ByteRegion Physical HeapTrace

/-- Capacity (including class padding) proves presence. Only the initialized
    prefix of the vector supplies values to the slice-borrow. -/
theorem readable (v : Physical.Vector) (ok : v.valid (view h ep m))
    (back : ∀ b, v.block = some b → MappedCapacity.Backed m b.extent) :
    Readable m v.pointer v.bytes := by
  intro i hi
  cases placed : v.block with
  | none =>
    have alloc := ok.2.2.2
    rw [placed] at alloc
    have size := ok.2.1
    omega
  | some b =>
    have sub := Footprint.payloadWithin ok placed
    obtain ⟨x,atByte⟩ := MappedCapacity.sub (back b placed) sub (v.pointer+i)
      (Nat.le_add_right ..) (by change v.pointer+i < v.pointer+v.bytes.length; omega)
    have value := ok.2.2.1 i hi
    change (m (v.pointer+i)).getD 0 = _ at value
    exact atByte.trans (congrArg some (by simpa [atByte] using value))

theorem vectorOrigin (l : Layout h) (v : Physical.Vector) (valid : v.valid (view h ep m))
    (bytes : Readable t v.pointer v.bytes) : Origin l t v.pointer v.bytes := by
  have alloc := valid.2.2.2
  cases placed : v.block with
  | none =>
    rw [placed] at alloc
    have size := valid.2.1
    have nil : v.bytes = [] := List.length_eq_zero_iff.mp (by omega)
    simpa [Vector.pointer, placed, nil] using (Origin.empty : Origin l t 0 [])
  | some b =>
    rw [placed] at alloc
    have bound := Nat.le_trans valid.2.1 (Nat.le_max_right 16 v.capacity)
    rw [alloc.2.2.2.1] at bound
    exact .heap b alloc.1 (by simpa [Vector.pointer,placed,memberSpan,Span.within,Span.stop] using bound) bytes

def allow : List UInt8 := [71,69,84,44,32,72,69,65,68]

/-- RBP of status is 384 bytes above parser RBP. The final three LEAs
    before the audited call select the output and two argument homes. -/
def registers (base bx r14 r15 : Nat) : RegistersIn :=
  ⟨bx,r14,r15,base+10304,HeaderFrameSites.statusReturn,base+10032,base+10272,base+10256⟩

/-- The two source words are in r8 and r9. These are all five
    memory writes from their transfer through the parser call. -/
def callerStores (p n literal : Nat) : Stores :=
  [(10272,p),(10280,n),(10256,literal),(10264,9),(9928,HeaderFrameSites.statusReturn)]

theorem pairs {m : BytesMem} (pw : p < 2^64) (nw : n < 2^64) (aw : literal < 2^64) :
    let atCall := stores m base (callerStores p n literal)
    pair atCall (base+10272) = some (p,n) ∧
      pair atCall (base+10256) = some (literal,allow.length) ∧
      word atCall (base+9928) = some HeaderFrameSites.statusReturn := by
  dsimp only [pair]
  simp only [Nat.add_assoc, Nat.reduceAdd]
  repeat' rw [readStores (by simp [callerStores,HeaderFrameSites.statusReturn,pw,nw,aw])]
  simp [ParserBoundary.stored,callerStores,allow]

def scratch (base : Nat) : Span := ⟨base-8,9944⟩

/-- A successful growth exposes its actual floor. The stack reservation and
    file-backed literal have the layout of the running process at that cut. -/
theorem guarded {base bx r14 r15 : Nat} (host : StackGrowth.Host)
    (live : floor ≤ base+9928 ∧ base+10304 ≤ top) (align : floor%4096=0 ∧ top%4096=0)
    (width : top < 2^64) (regs : bx < 2^64 ∧ r14 < 2^64 ∧ r15 < 2^64)
    (l : Layout h) (bp : l.bp = base+9920) (stackTop : top ≤ l.stack.stop)
    (mapped : ∀ next, StackGrowth.Run host (base+9928) floor top JoinedEntry.guard (.ready next) →
      l.stack.base ≤ next)
    (v : Physical.Vector) (m : BytesMem) (literal : Nat) (lw : literal < 2^64)
    (inFile : (memberSpan literal allow).within l.image)
    (im : Image h m reg) (valid : v.valid (view h ep m))
    (back : ∀ b, v.block = some b →
      MappedCapacity.Backed m b.extent)
    (bytes : Readable m literal allow) :
    let r := registers base bx r14 r15
    let input := stores m base (callerStores v.pointer v.bytes.length literal)
    (∃ next t, StackGrowth.Run host (base+9928) floor top JoinedEntry.guard (.ready next) ∧
      next ≤ base-8 ∧ enter r base input = some t ∧ Saved t base r ∧
      pair t (base+9904) = some (v.pointer,v.bytes.length) ∧
      pair t (base+9888) = some (literal,allow.length) ∧
      JoinedEntry.QualifiedLoan t h (scratch base) v.pointer v.bytes ∧
      JoinedEntry.QualifiedLoan t h (scratch base) literal allow ∧
      (frame base).stop+8 ≤ r.dest ∧ r.dest+224 < 2^64) ∨
    StackGrowth.Run host (base+9928) floor top JoinedEntry.guard (.trap 8 407 1) := by
  rcases JoinedEntry.guardEntry host ⟨live.1,by omega⟩ align with ⟨next,run,_,room,low⟩ | trap
  · have floorIn := mapped next run
    have extent : (scratch base).within l.stack := by
      change l.stack.base ≤ base-8 ∧ base-8+9944 ≤ l.stack.stop
      omega
    have frameIn : (frame base).within l.stack := by
      change l.stack.base ≤ base ∧ base+9928 ≤ l.stack.stop
      omega
    have bounds := SlotBytes.bounds valid
    obtain ⟨rq,ms,pc⟩ := pairs (m:=m) (base:=base) bounds.1 bounds.2.1 lw
    let atCall := stores m base (callerStores v.pointer v.bytes.length literal)
    have keep {area} (apart : l.stack.separate area) : Agree m atCall area := by
      have high : top ≤ l.stack.base + l.stack.bytes := stackTop
      apply stays
      intro item member
      apply subframe _ apart
      simp only [callerStores,List.mem_cons,List.not_mem_nil,or_false] at member
      rcases member with rfl|rfl|rfl|rfl|rfl <;> unfold wordAt Span.within Span.stop <;> dsimp <;> omega
    have heapKeep (p k) (liveBlock : Arena.reserved h p k) :=
      keep (l.stackHeap p k liveBlock)
    have im' := PoolContinuation.metadataFrame im (keep l.stackTable.symm)
      (fun p k h off hi => subAgree (headerWord p k off hi) (heapKeep p k h))
    have rqOrigin : Origin l atCall v.pointer v.bytes := by
      apply vectorOrigin l v valid
      have init := readable v valid back
      cases placed : v.block with
      | none =>
        have alloc := valid.2.2.2
        rw [placed] at alloc
        have size := valid.2.1
        intro i hi
        omega
      | some b =>
        have alloc := valid.2.2.2
        rw [placed] at alloc
        exact keepReadable init (subAgree (Footprint.payloadWithin valid placed)
          (heapKeep b.base b.cls (Arena.ownedReserved alloc.1)))
    obtain ⟨t,ent,save,req,method,loan,lit⟩ := JoinedEntry.entry (r:=registers base bx r14 r15)
      l im' bp (scratch base) extent (by change base-8+9944 ≤ l.bp+16; omega) frameIn
      (rqOrigin) (.image inFile (keepReadable bytes (subAgree inFile (keep l.stackImage))))
      (by simp [CallerSized,registers]; omega) rq ms (Or.inl (by change base+9928 ≤ base+10272; omega))
      (Or.inl (by change base+9928 ≤ base+10256; omega)) bounds.1 bounds.2.1 lw (by decide) pc
    exact .inl ⟨next,t,run,low,ent,save,req,method,loan,lit,by
      change base+9928+8 ≤ base+10032; omega,by change base+10032+224<2^64; omega⟩
  · exact .inr trap

#print axioms guarded
end StatusCaller
