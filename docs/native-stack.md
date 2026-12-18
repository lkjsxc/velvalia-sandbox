# Native stack contract

The x86-64 compiler emits one guarded frame constructor for checked functions,
generated drops and handwritten helpers. At entry the caller owns the incoming
return word. Before saving BP, check that SP minus the frame size minus 16
does not borrow and is at least the inclusive floor in R13. The extra words
cover saved BP and one outgoing return address. Extra arguments require a
separate check for their padded area plus eight bytes. A frameless wrapper
must charge eight bytes before making another call. The Linux file and
directory wrappers do this after validating the path.

A guard can destroy A, R11 and flags. Growth preserves the six incoming
integer arguments, R10, BP, B, R12, R14 and R15. It changes R13 only on
success. Shared helpers inherit the direct intrinsic's source site through
the terminal diagnostic slots in the context. Startup uses file zero, line
one before entry is known. Generated cleanup uses its source base, line one.
A failed check is terminal R0008. A child that has not validated its transfer
exits silently with status 126.

## Linux ownership

This assumes one executing stack per process, 4096-byte pages, x86-64 Linux
syscalls and a profiling signal handler on its own stack. A forked child
has an independent address space. The handler never grows or trims this
stack. Neither cold operation uses a hardware call or a stack spill.

For an aligned floor F, top T and page size P, the runtime owns
`[F-P,F)` as PROT_NONE and `[F,T)` as read-write. Startup takes two pages
below the kernel stack with MAP_FIXED_NOREPLACE and enables only the high
page. An unexpected address is released immediately. Optional initial
reservation counts both pages and halves on refusal.

Growth acquires Q bytes immediately below the existing guard with the same
non-replacing mapping operation. It enables the new usable interval first,
then the single old guard page. Only then does it publish F minus Q. A
failed protection change releases the new acquisition. Smaller attempts
stop at the page-rounded minimum. Trimming first protects the page below
the page containing SP and then releases the old prefix, including the old
guard. A failed release is terminal because ownership would be uncertain.
On a required extension, a failed rollback goes straight to the active
check's failure branch after restoring its inputs. A static check supplies
its own coordinates and a helper check uses its inherited coordinates.
Optional startup reservation and ordinary map and remap trims lack a source
span. Their terminal releases use file zero, line one even if a previous
resource call left different coordinates in the context.

Firmware and interrupt veneers have separate stack contracts. UEFI and
its user image retain fixed stacks. The independent host broker uses the
kernel stack. None of these paths acquires a managed Linux stack.

## Reproduction

`bash tools/resource-test.sh target/velvalia` checks the memory limits,
[reviewed emitter sites](../tools/native-stack.sites), assembler refusals,
direct and unit-linked ELF guards and local worker and file operations.
The inventory records a SHA-256 digest for every module in the native and
x86 trees after normalizing CRLF to LF. This includes register selection,
loop bounds, branch predicates and constants, even in modules without
assembler calls. Module roles and the operation list help review code,
data, cached fragments and the separate stack domains. The two ELF
inspections cover only the specimens they decode. Review the entire
affected module diff before regenerating the inventory from the repository
root with

```sh
find src/native.vva src/native src/x86.vva src/x86 -name '*.vva' -type f |
    LC_ALL=C sort | xargs perl tools/native-stack-pin.pl > tools/native-stack.sites
sh tools/native-stack-pin.sh
```

For the Linux boundary checks run
`bash tools/native-stack-test.sh target/velvalia --debug` with a Python-enabled
GDB and permission to trace its own processes. The harness varies the idle
space below a real call by relocating its return word. It exercises the
emitted cold routines with controlled syscall outcomes and checks the
reported file and line after a failed release with stale helper coordinates.
It inspects the child's mappings and deliberately reads the protected
byte in an isolated process.
Only this last probe should receive SIGSEGV. A forced SIGPROF at growth
checks the interrupted SP and PC, the separate signal stack and the
profiler's attribution of the sample. The direct image authenticates
a local child. Unit linking uses original checked IR and a cold and warm
store. Its entry executes the unsealed-file refusal path. Authenticated
child grants require the direct image route.
