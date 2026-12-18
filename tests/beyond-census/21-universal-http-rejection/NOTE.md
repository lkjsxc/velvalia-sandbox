# Universal rejection of invalid header names

The checked execution model covers supported HTTP/1.0 and HTTP/1.1 request
lines followed by CRLF-delimited header lines up to the first empty line. A
field name is the byte prefix before the first colon. A byte outside the token
set at any name offset in any field leads to `Err(400)` in the model of
[`http_protocol::parse_with_methods`](../../../library/http_protocol.vva)
for every representable method allowlist. The linked proof uses the status
caller's `GET, HEAD` literal and the runtime and loop-head premises below.

The offline fixture independently specifies the token alphabet. It passes 93
complete single requests through the real parser on each engine. It varies one
visible ASCII byte in `Bad<byte>Name` as the first header and excludes colon,
which delimits the name. Two additional requests put the invalid byte in the
second header or in a name longer than eight bytes. Production returns 400 in
both. Each caller mutant is compiled from a separate copy of the production
provider. It agrees with all 93 template results and returns 200 only for
its designated witness among the two extra requests.

The unsupported-version control returns 505 before field parsing, even with
an invalid name in the following header line. The conditional composition
proof in [`HttpRejection.lean`](../../../formal/HttpRejection.lean) uses the
wire framing, terminating prefixes to successive loop heads, and rejection
at the invalid byte. The [framing lemmas](../../../formal/HttpFraming.lean)
identify the first CRLF and colon and show that each field consumes a
nonempty part of the wire. A separate lemma for the parser's strict
line scan permits an early 400 on a bare CR or LF in that prefix.

The optional [scalar witness](../../../formal/check-http-classifier.sh)
accepts a serialized checked module, a zero-based caller index and a
zero-based call instruction. Its file bridge reads the complete callee
from the actual call operand. Lean evaluates that callee's scalar
instructions on all 256 byte values and checks agreement with the token
alphabet. This result covers the callee's return, with caller reachability,
view provenance and native refinement still to establish.

The optional [name-loop audit](../../../formal/check-http-name-control.sh)
takes the checked module, caller index and index-initializer instruction
of the range-based parser. It checks all incoming and outgoing edges from
the field load through the scan backedge. Within that region it binds the
name to field zero of the colon split, follows the same view and index
through the length test and byte read, checks the selected classifier, and
follows the error variant and payload through the drops to the return.
It checks the concrete dropped types for custom destructors and records
the slots in order. The two real caller variants fail the control audit.
Two admitted literal substitutions keep the control graph and fail the
operand audit. The driver also runs the scalar kernel witness on the same
file and numeric call.

The [name step lemmas](../../../formal/HttpNameStep.lean) cover a fixed
byte view and a shared index for the length guard and byte read. They give
400 for a rejected byte, show the accepted-byte increment fits in 64 bits,
and show the number of remaining bytes decreases on that increment.
The [framing audit](../../../formal/HttpFramingPaths.lean) follows the
numeric delimiter, CRLF and emptiness calls in the admitted file. It
symbolically executes each reachable helper branch to its return or
backedge. The two returned views retain their argument-zero return
bounds. Each indexed read, checked increment and exclusive range appears
in the extracted path, including operations whose result is discarded.
Reversing the two views in either helper passes ordinary IR admission
and must fail this audit.

The [framing and rejection proofs](../../../formal/HttpFramingRun.lean)
interpret those paths on a live input view of representable length. The
delimiter scan returns the first cut or the fallback tuple. CRLF returns
400 for a bare CR or LF, and otherwise returns the exact prefix and
remaining suffix at the first delimiter. At a framed bad field, the model
either returns the early 400 or reaches a rejected byte after finitely
many accepted bytes of that same name. The classifier premise is its
answer on every byte. The driver checks it against the emitted callee.

For every [supported request line](../../../formal/HttpRequestLine.lean),
the token and visible-byte premises exclude bare CR and LF in the method,
target and version. The strict CRLF scan therefore returns the original
line and a header view starting at its length plus two, for every live,
representable input view.

The [method-search proof](../../../formal/HttpMethodProgress.lean) starts
from the two space-delimited request-line views. On a supported version
it models the HEAD comparison and a terminating search through every
representable allowlist. A failed comparison advances to the successor
of the comma just read, or exits on the final field. The
[comparison proof](../../../formal/HttpMethodCompare.lean) follows the
two trim loops and relates slice equality to equality of the input bytes.
The driver checks the selected callees and the restart cursor against the
emitted file. Its old-cursor control passes ordinary IR admission.

The [request guard audit](../../../formal/HttpRequestPaths.lean) checks both
space splits, nonempty tests and byte loops against the emitted caller. It
binds the method load at instruction 76 to the classifier at 77 and checks
both range comparisons on the same target byte. Each successful backedge
retains the component view and supplies the incremented index. The
[execution proof](../../../formal/HttpRequestSteps.lean) reaches the version
test after finitely many iterations over a supported method and target.
The driver also checks a stricter target upper bound that would exclude
the visible byte 126.

The [field-value proof](../../../formal/HttpFieldValue.lean) follows the two trim
loops and the validator on their returned slice. It proves the scan terminates
and accepts exactly the views containing only tab or bytes at least 32 other
than 127. The [operand audit](../../../formal/HttpFieldValuePaths.lean) checks
the second colon-split projection, both direct calls and every incoming edge
in the validation window. The 400 exit drops the trimmed view before the
name-error cleanup and returns the same variant it constructed. The stricter
control changes the lower bound from 32 to 33 in the selected callee.

The [entry proof](../../../formal/HttpRequestEntry.lean) joins the supported
request line to the header suffix at instruction 409. It follows the actual
method and target operands, both supported-version branches, and the initial
saved options and flags. The [header iteration](../../../formal/HttpHeaderIteration.lean)
shows that each earlier field either returns 400 or continues with the
suffix after its first CRLF. The [earlier-field reader](../../../formal/HttpFieldComposition.lean)
checks the selected value helpers, status returns, saved owners and 21 call
sites on that continuation. On the extracted paths an invalid name in any
header therefore reaches rejection, for every representable method allowlist.
The driver checks nine admitted changes to request entry and loop state
on each input. The scalar quotation still checks the selected token callee.

The execution model assumes live views, successful resource operations and
the specified string and vector cleanup. The linked qualification extends
that model through physical cleanup to the saved status caller.

For a linked observation, stage `linked-probe.vva` as `main.vva` beside
the production `http_protocol.vva`. The checked IR selects caller 24 and
initializer 564 in that fixture.
Append `--probe-elf` to the audit command to build two ordinary Linux
x86-64 probe ELFs from those checked files with optimization disabled.
The changed status literal identifies a single immediate byte in the
executable segment. Starting at the adjacent direct call, the byte audit
decodes the classifier-result test, branch, error tag and 16-bit payload
store. Both relative targets must fall inside the executable segment.
The check follows the status spill and result slots by frame displacement.
This observation assumes entry at the reported call, a live writable parser
frame and a canonical classifier boolean in the return register.

## Native calls and cleanup

In the unoptimized Linux x86-64 probe, the invalid-name path carries 400
through the three option drops to the caller's result copy at file offset
`0x8410`. The changed IR literal carries 422 through the same spill and
reload. Starting at the header-loop entry `0x7cfd`, the
[byte audit](../../../formal/http-header-frame.py) follows 83 direct calls
to 16 distinct destinations and follows their callees through 27 helper
bodies. Eleven calls return aggregates into the parser frame. Their 33
write ranges, the call return addresses and the parser's own stores are
checked against the six saved words, including the hidden result pointer.

The [frame proof](../../../formal/HttpHeaderFrame.lean) also checks that
calls preserve both connection flags, all three owned options and the
ten-byte tag and status header of every error result. At all 15 copy
sites every reached incoming path drops the three options in the same order.
The audit follows the tag test into the string descriptor and its release
pointer. It checks the replacement drops, the six temporary drops, both
directions of the 224-byte result copy and the final register restores.
Ten static controls exercise wrong destinations, an incorrect payload
reload, cleanup bypasses and changes to the drop or copy instructions.

To reproduce the linked image, set `compiler` to the absolute path of the
bootstrapped velvalia compiler with guarded native frames, SHA-256
`d88f6d0a3247787b3e78d1072ef5a1ba99a73b292768e94f6f0419e64bc2d775`.
Put Lean 4.19.0, Python 3, GNU `objdump` and `patch` on PATH and start in the proof
checkout.

```sh
row=tests/beyond-census/21-universal-http-rejection
bash "$row/qualification/replay.sh" "$compiler" "$prior_sources"
bash "$row/qualification/positions.sh" "$compiler"
```

Both engines print `93,400,400,505` for the linked probe. Its ELF SHA-256 is
`19b3fa6e391e434b35c15e5feb2d18a8a985075322749a4373606ad22eb60b72`.
The audit locates guarded entries by frame size and source, decodes the call
edges and emits the observed store sites and return PC for Lean. Its generated
`HeaderFrameSites.lean` SHA-256 is
`ede9d4107162b6317dac353ee50d53db9e24d3547768822d119005b75ddee965`.
The linked checker binds the caller's
two slice arguments and saved return address at `0x406a9c`. On the same
`probe.vvair`, the name-loop audit takes caller 24 and initializer 564. Its
scalar witness reads the classifier from instruction 579. The resulting
native call is at file offset `0x8392`.
The audit assumes the recorded static ELF layout, 4 KiB pages, a live
header-entry frame with RSP at RBP minus 9920, successful stack guards,
nonwrapping addresses and a caller-provided
224-byte output buffer disjoint from the live parser frame. Heap writes,
release, stack growth and trap capture use the linked runtime contracts.

The [return proof](qualification/HeaderCallReturn.lean) connects each
rejection cause to its protected result header and the decoded stores to
the physical cleanup theorem. It derives heap-write separation from the
allocator table, reserved block or fresh mapping that contains the write.
Given the ownership history, initial saved words and constructed error
header in that same memory, cleanup releases exactly the observed owners
and the saved caller receives 400. To rebuild the combined
proof, set `prior_sources` to the extracted `physical-117.tar.gz` source
archive with its ordered `modules.txt`. The [replay script](qualification/replay.sh)
verifies the historical manifest and every source. In a temporary directory
it translates the namespace and parameterizes the cleanup lemma by the copy
address supplied by the certificate. The linked proof binds that address and
source slot to the generated table. The script builds the checked IR and ELF
from the current provider, generates the frame and copy-site tables from that
ELF, and rebuilds all 126 modules with an empty import path.

## One memory from caller to result

[`HeaderMemory.lean`](qualification/HeaderMemory.lean) carries the two
caller loans through the header loop. It keeps the allocator image, stack
geometry, table mapping and owner banks across local stores, byte pushes
and each full-capacity resize. The resize itself is a stated allocator
contract. The [exit lemmas](qualification/HeaderExit.lean) release a failed
UTF-8 temporary and place the 400 error header for each of the 15 rejection
causes at its audited store pair. [`HeaderFields.lean`](qualification/HeaderFields.lean)
proves by induction on the field path that every terminating branch produces
the owner plan, the field history and the error header in that memory.

[`HeaderEntry.lean`](qualification/HeaderEntry.lean) joins this run to the
saved words and loans returned by `StatusCaller.guarded`. Its `universal`
theorem takes a supported request line, framed headers with an invalid
name in any field, and a representable header length. The request-entry
proof chooses the rejection cause. The physical cleanup then releases the
observed owners, and the status caller receives 400 with its registers
restored. The remaining premises are as follows.

- The allocator resize contract and enough credit for the header bytes.
- The allocator invariant at the loop head.
- Stores between entry and the loop head stay off the two loans and fit the audited frame ranges.
- One result-copy certificate for each cause in the image.

The resource exclusions still apply. Unsupported versions are outside the
theorem, and the probe checks that `HTTP/9.9` returns 505 before the loop.

The [positional check](qualification/positions.sh) copies the probe with a
second name longer than eight bytes, `LongerBad/Name`, and keeps the original
probe and its native offsets unchanged. Production prints
`93,400,400,400,505` on both engines. Three caller mutants each return 200
only on their witness. The [prefix-only mutant](prefix-only.sed) checks the
first eight bytes of each name. All three fail the name-loop control audit.

```sh
bash "$row/qualification/positions.sh" "$compiler"
```
