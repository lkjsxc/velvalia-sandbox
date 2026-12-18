# A mutation certificate for emitted Counter IR

`sh formal/check-sealed-binding.sh` emits and checks the counter and its source variants, quotes each complete IR file, and replays their actual instructions in Lean 4.19.0. The certificate names an instruction by its numeric function, zero-based body ordinal after locals, and original source token. The runner checks the first source record against the path passed to the producer. A second, untrusted pass prints a normal form so the 512 physical cases can reuse it. The kernel verifies `decode rows = some program` before that normal form enters a file theorem.

## Executable scope

The decoder requires the Counter layout and two reference types, the signatures and table positions of `make`, `increment`, `read` and `probe`, and typed operations in every arm, including unreachable suffixes. It accepts source-zero locations. Calls to the reader or method pass a loan of probe local 2. A mutable reborrow of parameter 0 keeps the parent alive. The child is consumed by `replace`, which returns the old aggregate to its destination. `drop` then destroys that scalar-only value. Arguments, assignments, constructors and arithmetic consume their inputs. Copies preserve their source. Calls propagate the heap on either exit. The first trap stops the caller before its next row.

| Body | Decoded effects |
| --- | --- |
| `make` | Short-circuit signed range tests, explicit panic, signed remainder, cast to byte, carry comparison, detached struct construction, local moves, drops and return. |
| `increment` | Reads through the incoming exclusive reference, compares the cached word, branches, adds a checked i64, calls the actual constructor, reborrows, exchanges the whole receiver and drops the old value. The partial provider also stores a byte through `deref field 0`. |
| `read` | Uses the shared reference to select 256 or the widened low byte. The model uses the cached field. Both abstract observer roles in the predecessor evidence are instantiated by this single emitted reader. |
| `probe` | Constructs the owned local, calls the reader under a shared borrow, saves the word, calls the method under an exclusive borrow, rereads, copies the saved word and subtracts. |

The decoder rejects additional callees, top-level destructor declarations, owner copies, nested field paths, indirect calls, loops and unsupported types or opcodes. The slot rules refuse a reached overlapping loan or an escaping reference. Ordinary checked-IR admission supplies projection authority and ownership legality, including on other paths.

## The checked laws

`normalAndTrap` gives the exact public advance and a valid physical post-receiver on normal exit. A full counter takes the explicit panic at the named site, with the entry receiver and no recorded write. This is equality of the three physical fields. The shared `Calls.Located` carries the instruction identity for explicit and arithmetic traps. Checked signed arithmetic uses `CheckedOp.atRow`.

There are 256 non-full entries and 256 full entries. At capacity, any low byte is valid because the carry masks it. A coverage lemma reduces arbitrary valid receivers to those two families. The constructor's out-of-range proof works for every i64 word by checking its actual branch prefixes and their entire live frames. `ownerEvidence` supplies the sealed-mutation kernel's existing evidence for the decoded operations. The file and client judgments require successful decoding and discharge over the selected bodies. The client claim concerns the named operand on the executed path of this closed probe. On normal return the write site identifies the final publication. On the good trap path the write record stays empty.

| Control | Located result | Both production engines |
| --- | --- | --- |
| Carry at 255 | Publish at `(1,22,@12:5)` and return 256 to the reader | The difference is 1. |
| Full at 256 | Panic at `(1,6,@10:28)` before any write | `full.vva:10: R0016 counter full` |
| Lost carry | Refuse publication at `(1,27,@13:5)`. Cache 256, reader 0 | The difference is −255. |
| Partial write | Refuse write `(1,7,@11:9)`. The later panic is `(1,10,@12:9)`; the retained receiver has low byte 1 | `partial.vva:12: R0016 counter full` |
| Retarget same-token evidence | Claiming row 7 for the full panic or row 23 for publication refuses | The same files still panic on line 10 or return 1. |
| No write or same-byte write | A no-op is refused at its return `(1,2,@9:5)`. Writing back the identical byte before the expected panic violates the staged certificate at `(1,7,@11:9)`, although the physical receiver is equal. | No-op returns 0. The same-byte twin reports `touch.vva:12: R0016 counter full`. |
| Stale client law | At `(3,12,@23:5)` the right operand came from read call 4, epoch 1. The left came from call 10, epoch 2. Only the left operand discharges a current observation | The arithmetic returns 1. |

The runner compares exact path, line, message, exit status, stdout and stderr. Successful executions print a value. The engines do not consume the external law claim or expose the aborted caller's memory. Their diagnostics show the source line; the checked IR distinguishes ordinals even on the same line and column.

## Production boundary

The external proof still trusts the file/quotation bridge, ordinary production admission, correspondence of the modeled operations to the interpreter and runtime, resource success, native optimization and lowering, and the diagnostic renderer. It binds the admitted original image, as serialized by `ir`. Native can select a different rechecked image. On these six inputs, the runner also compares the profiled build's selected IR byte-for-byte against the quote input. That measurement covers this producer and build configuration. Machine code, padding and allocation generations remain outside the theorem.

At E0/slice 1, `build-units` would resolve the authenticated consumer, import slot, provider principal, export and universal proposition against the actual final `CheckedUnit` graph and layout. Replay must bind the constructor, reader, method, exact use/loan and reachable cleanup. Recheck after graph changes or justify preservation through selection of an optimized image. Publish only after all required laws discharge, keeping the prior image on failure.

Beyond the one exclusive reference, identify each live place by allocation incarnation and projection, suspend and restore parent loans across reborrows and control-flow joins, frame disjoint places, and revoke the current-observation rights of every overlapping alias.
