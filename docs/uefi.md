# x86-64 UEFI target

## Scalar route

`velvalia check --target x86_64-uefi SOURCE` checks the ordinary program and
admits the selected scalar entry. `velvalia build` with the same target writes
a PE32+ EFI application. Both commands accept source or checked IR and select
`main`, then `probe`, unless given `--entry NAME`. The default image path adds
`.efi` to the input path.

The entry is `fn() -> u8`. Reachable functions may use unit, Boolean, character,
floating-point and at most 64-bit integer locals and results. The admitted
operations cover scalar computation, control flow and direct calls. Admission
rejects host grants, indirect calls, storage requiring allocation and other
effects. Target builds use the original independently checked IR.

The image uses the compiler's x86-64 instruction selector and PC-relative
relocations. The UEFI entry uses the X64 firmware loader ABI, disables maskable
interrupts and switches to a 64 KiB image-resident stack. The existing function
prologues enforce its floor. The shim records the numeric trap code, source file
index and line in a private zero-initialized page. Firmware still owns services
and the active page tables during this probe. The image assumes ring 0 and the
QEMU debug-exit device at port `0xf4`.

Image results 0–125 write that byte to debug-exit. Stack exhaustion writes 127.
Other traps and results outside 0–125 write 126. QEMU reports `2 * value + 1` as
its process status. The writer emits three sections for code, zero-filled stack
and trap storage, and base relocation padding.
Build with `--stats` to count the platform text and checked text separately.
Their sum excludes PE headers, relocations, section padding and zero fill.

Run the source, IR and firmware checks with
`sh tools/uefi-s1-test.sh target/velvalia`. The test defaults to TCG
`pc-q35-8.2` and OVMF 4 MiB firmware. Set `QEMU_SYSTEM_X86_64`, `OVMF_CODE`
and `OVMF_VARS` to select the installed tools and firmware. QEMU modifies a
private copy of the variables image for each boot.

## Sealed machine route

The machine entry has signature `fn(BootServices) -> u8`. Build the specimen
with `velvalia build platform/uefi/main.vva --target x86_64-uefi --grant
serial/com1 --grant timer -o machine.efi`. `check` accepts the same target and
grants, and identifies a missing grant at its reachable sealed leaf. The
machine route admits stack-backed aggregates and views as well as scalar
operations. It binds the six trapping leaves by their numeric checked function
slots after verifying their signatures and capability type slots. It refuses
constructors and field projections that would expose a protected token.

The image receives a linear `BootServices` token and forwards the UEFI image
handle and boot-services table only inside the firmware leaf. That leaf accepts
an aligned mutable slice of words with an extent between 8 and 8192 for
`GetMemoryMap` or a one-word key for `ExitBootServices`. The checked specimen
validates the descriptor stride, total extent, physical alignment and page
count. It supplies one deliberately stale key, acquires a fresh map and retries.
The successful exit permits one transfer to affine `Machine`, whose split
reserves COM1 and timer authority. Descriptor contents grant no frames. UEFI
owns the initial page tables and its identity mappings stay active during M0.

The native device leaves assume one x86-64 q35 CPU with the legacy COM1 UART,
8259 PIC and 8254-compatible PIT. A private IDT delivers the one-shot timer at
vector `0x20`. The wait leaf enables interrupts around `hlt`. Its native
interrupt veneer records and acknowledges the event, then returns to the wait
leaf. An independent QEMU debug channel records the stale-key refusal, serial
read readiness, timer arming and delivery. COM1 carries only the specimen's
serial trace. Values returned by the checked entry still use debug exit.

Run `python3 tools/uefi-m0-test.py target/velvalia` with the firmware variables
above to compare QEMU against the deterministic interpreter model. For manual
interpreter execution use `velvalia run platform/uefi/main.vva --target
x86_64-uefi --grant serial/com1 --grant timer --engine interpreter -- 65`.
The model reports serial bytes, timer vector, retries and the entry result or
idle state. Pass `--entry masked` to keep the timer masked. The QEMU masked
case observes one second of serial silence after arming and checks that QEMU
is still running before terminating the private instance.

## M1 memory and child route

The checked specimen is [kernel.vva](../platform/uefi/kernel.vva). Build a
read-only child image from source and then embed it in the EFI image:

```sh
velvalia build tests/uefi/user/success.vva --target velvalia-user -o child.vvauser
velvalia build platform/uefi/kernel.vva --target x86_64-uefi \
  --grant serial/com1 --grant timer --user-image child.vvauser -o kernel.efi
velvalia run platform/uefi/kernel.vva --target x86_64-uefi \
  --grant serial/com1 --grant timer --user-image child.vvauser --engine interpreter
```

A v1 child is a checked, acyclic integer `fn() -> u8` with at most one page of
native text. The container binds the numeric entry slot, checked IR and native
text. On assembly the driver reads a regular file, rechecks the IR, and
compares newly emitted bytes with the stored native text. The loader copies the page before leaving the
firmware mappings. In the replacement tables the embedded copy is supervisor
read-only and non-executable, and the child copy is user read-execute. The user
stack is read-write and non-executable.

The sealed machine memory leaves install four-level tables, enable NX and
supervisor write protection, and retire the firmware CR3 and its global
translations before allowing frame allocation. Kernel text, stack, state and
tables have a frozen supervisor mapping. The active checked boot stack and
continuation retain their original virtual addresses in a supervisor-only
identity window. The user branch is absent from the high-half tables. No
kernel mapping covers either frame in the configured pool.

`FrameProvider.take` mints a must-consume frame or returns `None` on
exhaustion. The two frame roles are an immutable image page and a mutable data
page. `Child.map` accepts exactly the two user slots `0x40000000` and
`0x40001000` with rights matching the frame role. An occupied slot, an address
outside those slots, or incompatible rights return `Err(input_frame)`
without changing a PTE or any frame owner. On success the mapping holds the
owner. `Child.unmap` zeroes a live mutable page through its sole mapping,
clears the PTE and retires the translation before returning its frame. An empty
or out-of-window slot gives `None`. Release restores an unmapped frame to the
pool. Closing the child requires empty slots, and finishing the provider
requires both frames to be free and the child to be closed.

`cpu.run(&mut child, deadline)` requires the image and stack in their entry
slots. An unmapped child returns a value. A zero deadline returns immediately.
The native leaf enters CPL3 with the one-shot PIT armed for the positive
deadline in ticks. The exit, page-fault, trap and timer veneers return an
event with interrupts masked before resuming checked kernel code. The checked
kernel writes child fault and trap codes plus numeric source file and line to
COM1. The v1 model treats ordinary child completion as occurring before the
scripted positive deadline and models the explicit timer-expiry probe. The parity
fixture pins q35 TCG, the OVMF route, the memory size and the child/deadline cases.
The target reserves the four `velvalia-user … probe` trap messages used by
the fixtures to test hardware fault and timer delivery. Other trap messages
use the ordinary located child trap event.

Run `python3 tools/uefi-m1-test.py target/velvalia` with the S1 firmware
environment to exercise both engines, wrong-target refusal, checked-IR replay,
page reuse and hardware faults on write-to-executable and execute-from-writable
pages. To include the platform sources and user fixtures in the
lexical census, run:

```sh
tools/real-programs/census.sh --velvalia --source-root platform/uefi \
  --test-root tests/uefi .
```
