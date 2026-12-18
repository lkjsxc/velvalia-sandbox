import AllocatorNative

namespace AllocatorRefinement
open MovingVec

def p7 : Program := {doubleKeep := true}
def transpose : Program := {swapAfterCopy := true}
def shortCopy : Program := {shortCopy := true}
def missingFree : Program := {omitRelease := true}
def earlyHeader : Program := {earlyHeader := true}

/-- A closed recognizer of the complete reallocate function, not a general
    velvalia parser. Every statement/branch in this grammar is recognized
    in order. The caller supplies the extracted, left-trimmed source lines.
    Unknown statements, missing statements and combinations are refused.
    The null branch is recognized but not in the refinement domain. -/
def render (p : Program) : List String :=
  ["pub fn reallocate(pointer: u64, bytes: u64) -> u64 {",
   "if pointer == 0 {",
   "return allocate(bytes);",
   "}",
   "let block = pointer - 16;",
   "let old_size = 16u64 << raw_load64(block);",
   if p.doubleKeep then "if bytes <= old_size * 2 {" else "if bytes <= old_size {",
   "return pointer;",
   "}",
   "if old_size > 1048576 {",
   "let class = payload_class(bytes);",
   "let size = 16u64 << class;"] ++
   (if p.earlyHeader then ["raw_store64(block, class);"] else []) ++
   ["let replacement = raw_remap(block, add_extent(old_size, 16), add_extent(size, 16));",
    "if replacement == 0 {",
    "return raw_fail();",
    "}"] ++
   (if p.earlyHeader then [] else ["raw_store64(replacement, class);"]) ++
   ["return replacement + 16;",
    "}",
    "let replacement = allocate(bytes);",
    if p.shortCopy then "raw_memory_copy(replacement, pointer, old_size - 1);"
    else "raw_memory_copy(replacement, pointer, old_size);"] ++
   (if p.swapAfterCopy then
      ["let first = raw_load64(replacement);",
       "let second = raw_load64(replacement + 8);",
       "raw_store64(replacement, second);",
       "raw_store64(replacement + 8, first);"] else []) ++
   (if p.omitRelease then [] else ["release(pointer);"]) ++
   ["replacement", "}"]

def candidates : List Program := [good,p7,transpose,shortCopy,missingFree,earlyHeader]

def normalizeLine (line : String) : String :=
  if line = "if old_size >= bytes {" then "if bytes <= old_size {" else line

def decode (lines : List String) : Option Program :=
  candidates.find? (fun p => render p == lines.map normalizeLine)

theorem commuted_keep (bytes oldSize : Nat) : (bytes ≤ oldSize) = (oldSize ≥ bytes) := rfl

def sourceRun (lines : List String) (host : Host) (h : Heap) (p : Pointer)
    (bytes : Nat) (choice : Choice) (base : Nat) : Option Result := do
  let prog ← decode lines
  run prog host h p bytes choice base

def sourcePush (lines : List String) (host : Host) (ops : NativeOps) (h : Heap)
    (d : Descriptor) (x : Elem) (choice : Choice) (base : Nat) : Option PushResult := do
  let prog ← decode lines
  nativePush prog host ops h d x choice base

/-- Same universal client/physical requirement for all recognized bodies.
    Rejection of a mutation means a concrete valid witness contradicts it,
    not merely that the source drift checker fails or a tactic times out. -/
def Universal (lines : List String) : Prop :=
  ∀ (host : Host), HostLaws host →
  ∀ (h : Heap) (p : Pointer) (a : Header) (old : Block),
    WellFormed h → h.header p.epoch = some a → p.address = a.base + 16 →
    h.payload.get p.epoch = some old →
  ∀ (bytes : Nat) (choice : Choice) (base : Nat),
    HostAddress h p a old bytes choice base →
    ∃ out, sourceRun lines host h p bytes choice base = some out ∧
      reallocate .good h.payload (some p.epoch) bytes choice = some out.project ∧
      Contract h.payload (some p.epoch) old.cells bytes out.project ∧
      PhysicalLaw h p out

theorem decoded_universal {lines : List String} (decoded : decode lines = some good) :
    Universal lines := by
  intro host laws h p a old wf ha hp ho bytes choice base place
  obtain ⟨out,hr,hab,hc,hphys⟩ :=
    refinement laws wf ha hp ho bytes choice base place
  exact ⟨out,by simp [sourceRun,decoded,hr],hab,hc,hphys⟩

theorem decoded_native_push {lines : List String} (decoded : decode lines = some good)
    {host : Host} {ops : NativeOps} (hlaws : HostLaws host) (nlaws : NativeLaws ops)
    {h : Heap} {d : Descriptor} {a : Header} {old : Block} {g : Ghost}
    (wf : WellFormed h) (dv : DescriptorValid h d a old)
    (gv : Valid ⟨h.payload,g⟩) (ex : Exclusive g d.pointer.epoch)
    (full : d.length = d.capacity) (positive : 0 < d.capacity)
    (word : d.capacity * 2 * stride ≤ maxWord)
    {x : Elem} {rest : List Elem} (pending : g.pending = x :: rest)
    (choice : Choice) (base : Nat)
    (place : HostAddress h d.pointer a old (d.capacity * 2 * stride) choice base) :
    ∃ out, sourcePush lines host ops h d x choice base = some out ∧
      PushLaw h d g x rest choice out := by
  obtain ⟨out,hr,hl⟩ := native_full_push hlaws nlaws wf dv gv ex full positive word pending choice base place
  exact ⟨out,by simp [sourcePush,decoded,hr],hl⟩

end AllocatorRefinement
