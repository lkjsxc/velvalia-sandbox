import HeaderFields

namespace HeaderMemory
open Vva.HttpRejection Vva.HttpRejection.HeaderFrame
open FieldExecution Physical HeapTrace ByteRegion PoolLayout
open RawPrefix CoveredFields CutHistory

theorem Geometry.sub (geo : PhysicalRelease.Geometry h big) (sub : small.within big) :
    PhysicalRelease.Geometry h small :=
  ⟨subframe sub geo.table.symm |>.symm,fun b k hr => (subframe sub (geo.stack b k hr).symm).symm,
    geo.metadata,geo.neighbors⟩

/-- The status caller's two loans fix the context. Its scratch span is the
    parser's live stack, so both loans are already apart from the frame and
    from the allocator table. -/
def entryContext (base p a : Nat) (req : Bytes) : Context :=
  ⟨base-8,memberSpan p req,memberSpan a StatusCaller.allow⟩

/-- From the loans and saved words of `StatusCaller.guarded`, through the
    stores before the header loop, any terminating header path in one memory
    reaches the physical cleanup and the caller's 400 result. The request line
    is the prefix before the first CRLF and the loop starts at its suffix. -/
theorem fromCaller {why : Cause} (baseAt : base = o+8)
    (rt : Runtime (entryContext base p a req))
    (entry : BytesMem) (beforeFields : List Edit)
    (saved : CallerReturn.Saved entry base (StatusCaller.registers base bx r14 r15))
    (wire : JoinedEntry.QualifiedLoan entry h (StatusCaller.scratch base) p req)
    (methods : JoinedEntry.QualifiedLoan entry h (StatusCaller.scratch base) a StatusCaller.allow)
    (prefixSites : ∀ e ∈ beforeFields, FieldLink.Range o (span e))
    (prefixSafe : Safe (entryContext base p a req) beforeFields)
    (split : req = line ++ crlf ++ headers)
    (loop : Mem) (atLoop : loop.bytes = run (run entry beforeFields) (initialStores o))
    (good : Good (entryContext base p a req) (fun _ => none) loop)
    (credit : rt.reserve loop.heap loop.region headers.length)
    (path : RawPrefix.AtCut (false,false) (p+line.length+2) headers t e seen len
      (ownerView (fun _ => none)) ⟨why,owners,flags⟩)
    (c : ResultCopy.Certificate image lo hi (HeaderCallReturn.linkedCopySite why) (2^32-9912) (2^32-sourceOffset why))
    (top : base+10304 < 2^64) :
    ∃ last pre region, Readable pre p req ∧ Readable pre a StatusCaller.allow ∧
      Outcome o base owners last pre region (StatusCaller.registers base bx r14 r15) why c flags := by
  let ctx := entryContext base p a req
  have origin : ctx.origin = o := by simp [ctx,entryContext]; omega
  have stack : ctx.stack = StatusCaller.scratch base := by
    simp [ctx,entryContext,Context.stack,StatusCaller.scratch]
  have away : Apart ctx ctx.stack := by
    rw [stack]; exact ⟨wire.2.2.2,methods.2.2.2⟩
  have tab : Apart ctx tableArea := ⟨wire.2.2.1,methods.2.2.1⟩
  have initLocal : Local ctx (initialStores o) := by
    intro e he
    simp only [initialStores,setFlags,List.cons_append,List.nil_append,List.mem_cons,List.not_mem_nil,
      or_false] at he
    rcases he with rfl|rfl|rfl|rfl|rfl <;>
      simp [span,store,Span.within,Context.stack,Span.stop,ctx,entryContext] <;> omega
  have whole : Slice ctx entry p req := ⟨wire.1,⟨Nat.le_refl _,Nat.le_refl _⟩⟩
  have rd : Slice ctx loop.bytes (p+line.length+2) headers := by
    rw [split] at whole
    have kept := (whole.keep prefixSafe).keep (initLocal.safe away)
    rw [← atLoop] at kept
    exact kept.tail
  obtain ⟨events,u,final,words,ops,fields,_,safe,plan,fin,tag⟩ :=
    executeFields (flags:=(false,false)) rt away tab path good
      (ReturnedStatus.words loop.bytes) rfl rd credit
  rw [origin] at fields tag
  rw [atLoop] at fields
  have borrows : ∀ e ∈ beforeFields ++ initialStores o ++ ops,
      (span e).separate (memberSpan p req) ∧ (span e).separate (memberSpan a StatusCaller.allow) := by
    intro e he
    simp only [List.mem_append] at he
    rcases he with (hb|hi)|ho
    · exact prefixSafe e hb
    · exact initLocal.safe away e hi
    · exact safe e ho
  have geometry : PhysicalRelease.Geometry u.heap (ParserCleanup.window base) :=
    Geometry.sub fin.geometry (by
      simp [ParserCleanup.window,Span.within,Context.stack,Span.stop,ctx,entryContext]; omega)
  refine ⟨u.state final words,u.bytes,u.region,?_⟩
  exact fromEntry baseAt loop.world entry beforeFields saved wire methods prefixSites
    fields borrows plan fin.image geometry
    (by rw [show base+9920-sourceOffset why = o+8+9920-sourceOffset why by omega]; exact tag) c top

#print axioms fromCaller

/-- Row 21 for the emitted status caller. Every supported request line
    followed by framed headers with an invalid name in any field enters
    the header loop with the actual request and allowlist prefix, then
    returns 400 to the caller after the physical cleanup. The resource
    premises are the allocator credit, the loop-head memory invariant and
    one copy certificate for each rejection cause in the image. -/
theorem universal (baseAt : base = o+8) (m : Authority.Machine) (checked : m.Checked)
    (supported : SupportedLine line) (framing : HeaderBytes headers lines)
    (bad : ∃ l ∈ lines, BadField l) (width : headers.length < 2^64)
    (rt : Runtime (entryContext base p a (line ++ crlf ++ headers)))
    (entry : BytesMem) (beforeFields : List Edit)
    (saved : CallerReturn.Saved entry base (StatusCaller.registers base bx r14 r15))
    (wire : JoinedEntry.QualifiedLoan entry h (StatusCaller.scratch base) p (line ++ crlf ++ headers))
    (methods : JoinedEntry.QualifiedLoan entry h (StatusCaller.scratch base) a StatusCaller.allow)
    (prefixSites : ∀ e ∈ beforeFields, FieldLink.Range o (span e))
    (prefixSafe : Safe (entryContext base p a (line ++ crlf ++ headers)) beforeFields)
    (loop : Mem) (atLoop : loop.bytes = run (run entry beforeFields) (initialStores o))
    (good : Good (entryContext base p a (line ++ crlf ++ headers)) (fun _ => none) loop)
    (credit : rt.reserve loop.heap loop.region headers.length)
    (c : ∀ why, ResultCopy.Certificate image lo hi (HeaderCallReturn.linkedCopySite why) (2^32-9912) (2^32-sourceOffset why))
    (top : base+10304 < 2^64) :
    ∃ method target version allowed why owners flags,
      SupportedEntry.Prefix p a line headers StatusCaller.allow method target version allowed ∧
      ∃ last pre region, Readable pre p (line ++ crlf ++ headers) ∧ Readable pre a StatusCaller.allow ∧
        Outcome o base owners last pre region (StatusCaller.registers base bx r14 r15) why (c why) flags := by
  obtain ⟨method,target,version,allowed,⟨why,owners,flags⟩,entered,path⟩ :=
    RawPrefix.request m checked line headers StatusCaller.allow p a supported framing bad width
  exact ⟨method,target,version,allowed,why,owners,flags,entered,
    fromCaller baseAt rt entry beforeFields saved wire methods prefixSites prefixSafe rfl loop atLoop
      good credit path (c why) top⟩

#print axioms universal
end HeaderMemory
