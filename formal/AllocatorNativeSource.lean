import AllocatorSource

namespace AllocatorRefinement
open MovingVec

/-!
The native emitter snippets are recognized as complete exact text, not as a
general x86 instruction decoder. These literal patterns were transcribed from
the pinned native emitter and reviewed against nativePush/nativeCleanup.
NativeLaws remains the explicit bridge from their emitted operations to the
projected instruction effects. No native machine-code claim follows solely
from this recognition.
-/
def expectedNativePush : List String := [
  "fn intrinsic_vec_push(&mut self, dst: usize, args: &[usize]) {",
  "",
  "let element = self.ty(args[1]);",
  "let stride = self.layout.stride(element);",
  "let ready = self.a.label();",
  "let grow = self.a.label();",
  "self.read(args[0], R8);",
  "self.a.store(BP, self.scratch[0], R8);",
  "self.a.load(R9, R8, 8);",
  "self.a.store(BP, self.scratch[1], R9);",
  "self.a.load(A, R8, 16);",
  "self.a.compare(R9, A);",
  "self.a.condition(5, ready);",
  "self.a.test(A, true);",
  "self.a.condition(5, grow);",
  "self.a.immediate(A, 2);",
  "self.a.bind(grow);",
  "self.a.immediate(C, (!0u64) / 2);",
  "self.check_compare(A, C, 7, 6);",
  "self.a.shift(A, 4, 1);",
  "self.a.store(BP, self.scratch[2], A);",
  "self.a.immediate(C, stride);",
  "self.a.mul(C);",
  "self.check_test(D, true, 5, 6);",
  "self.a.mov(SI, A);",
  "self.a.load(DI, R8, 0);",
  "self.a.call(self.runtime.reallocate);",
  "self.a.load(R8, BP, self.scratch[0]);",
  "self.a.store(R8, 0, A);",
  "self.a.load(C, BP, self.scratch[2]);",
  "self.a.store(R8, 16, C);",
  "self.a.bind(ready);",
  "self.a.load(R8, BP, self.scratch[0]);",
  "self.a.load(A, BP, self.scratch[1]);",
  "self.a.immediate(C, stride);",
  "self.a.imul(A, C);",
  "self.a.load(DI, R8, 0);",
  "self.a.rr(0x01, DI, A, true);",
  "self.copy_from_local(DI, args[1], element, 0usize);",
  "self.a.load(R8, BP, self.scratch[0]);",
  "self.a.load(A, BP, self.scratch[1]);",
  "self.a.immediate(C, 1);",
  "self.a.rr(0x01, A, C, true);",
  "self.a.store(R8, 8, A);",
  "self.intrinsic_unit(dst);",
  "}",
]

def expectedNativeCleanup : List String := [
  "TypeKind::Vec { inner } | TypeKind::Array { inner, .. } => {",
  "a.load(DI, BP, -8);",
  "match program.types[ty].kind {",
  "TypeKind::Vec { .. } => {",
  "a.load(A, DI, 0);",
  "a.store(BP, -16, A);",
  "a.load(A, DI, 8);",
  "a.store(BP, -24, A);",
  "}",
  "TypeKind::Array { len, .. } => {",
  "a.store(BP, -16, DI);",
  "a.immediate(A, len as u64);",
  "a.store(BP, -24, A);",
  "}",
  "_ => {}",
  "}",
  "if layout.storage(*inner).cleanup {",
  "a.immediate(A, 0);",
  "a.store(BP, -32, A);",
  "let next = a.label();",
  "let done = a.label();",
  "a.bind(next);",
  "a.load(A, BP, -32);",
  "a.load(C, BP, -24);",
  "a.compare(A, C);",
  "a.condition(3, done);",
  "a.immediate(C, layout.stride(*inner));",
  "a.imul(A, C);",
  "a.load(DI, BP, -16);",
  "a.rr(0x01, DI, A, true);",
  "drop_child(a, layout, drops, needed_drops, *inner);",
  "a.load(A, BP, -32);",
  "a.immediate(C, 1);",
  "a.rr(0x01, A, C, true);",
  "a.store(BP, -32, A);",
  "a.jump(next);",
  "a.bind(done);",
  "}",
  "if matches!(program.types[ty].kind, TypeKind::Vec { .. }) {",
  "a.load(DI, BP, -16);",
  "a.call(runtime.release);",
  "}",
  "}",
]

def expectedNativeLayout : List String := [
  "TypeKind::Vec { .. } => {",
  "value.bytes = 24;",
  "value.scalar = false;",
  "value.cleanup = true;",
  "}",
]

structure NativeText where
  push : List String
  cleanup : List String
  layout : List String
  deriving DecidableEq, Repr

def nativeRecognized (text : NativeText) : Bool :=
  decide (text = ⟨expectedNativePush,expectedNativeCleanup,expectedNativeLayout⟩)

def boundNativePush (runtime : List String) (text : NativeText) (host : Host)
    (ops : NativeOps) (h : Heap) (d : Descriptor) (x : Elem) (choice : Choice)
    (base : Nat) : Option PushResult :=
  if nativeRecognized text then sourcePush runtime host ops h d x choice base else none

def boundNativeCleanup (text : NativeText) (host : Host) (ops : NativeOps)
    (h : Heap) (d : Descriptor) : Option (Heap × List Elem) :=
  if nativeRecognized text then nativeCleanup host ops h d else none

theorem bound_native_push {runtime : List String} {text : NativeText}
    (decoded : decode runtime = some good) (recognized : nativeRecognized text = true)
    {host : Host} {ops : NativeOps} (hlaws : HostLaws host) (nlaws : NativeLaws ops)
    {h : Heap} {d : Descriptor} {a : Header} {old : Block} {g : Ghost}
    (wf : WellFormed h) (dv : DescriptorValid h d a old)
    (gv : Valid ⟨h.payload,g⟩) (ex : Exclusive g d.pointer.epoch)
    (full : d.length = d.capacity) (positive : 0 < d.capacity)
    (word : d.capacity * 2 * stride ≤ maxWord)
    {x : Elem} {rest : List Elem} (pending : g.pending = x :: rest)
    (choice : Choice) (base : Nat)
    (place : HostAddress h d.pointer a old (d.capacity * 2 * stride) choice base) :
    ∃ out, boundNativePush runtime text host ops h d x choice base = some out ∧
      PushLaw h d g x rest choice out := by
  simpa [boundNativePush,recognized] using
    decoded_native_push decoded hlaws nlaws wf dv gv ex full positive word pending choice base place

theorem bound_native_cleanup {text : NativeText} (recognized : nativeRecognized text = true)
    {host : Host} {ops : NativeOps} (hlaws : HostLaws host) (nlaws : NativeLaws ops)
    {h : Heap} {d : Descriptor} {a : Header} {b : Block} {g : Ghost}
    (wf : WellFormed h) (dv : DescriptorValid h d a b)
    (gv : Valid ⟨h.payload,g⟩) (ex : Exclusive g d.pointer.epoch) :
    ∃ t final, boundNativeCleanup text host ops h d = some (t,g.cells) ∧
      execute ⟨h.payload,g⟩ (.destroy d.pointer.epoch) = some (final,.destroyed g.cells) ∧
      t.payload = final.raw ∧ WellFormed t ∧ t.header d.pointer.epoch = none ∧
      Valid final ∧ final.ghost.owner = none ∧ final.ghost.dropped = g.dropped ++ g.cells := by
  simpa [boundNativeCleanup,recognized] using native_cleanup_sound hlaws nlaws wf dv gv ex

end AllocatorRefinement
