# Invalidation through resolved writes

Run `LEAN=/path/to/lean bash formal/check-write-invalidation.sh` with Lean
4.19.0 and a bootstrapped compiler. Set `VELVALIA_COMPILER` to repeat with
another compiler. The runner retains the unoptimized checked IR, ELF files,
engine results and axiom audit under `target/formal-write-invalidation.*`.

[WriteInvalidation](../WriteInvalidation.lean) proves that a fact is removed
when a resolved write and any dependency cover the same storage cell. A
region consists of a root and a stable field prefix. The proof counts every
resolved alternative in a loan. Inexact referents keep their enclosing
prefix. Before entering this model, dynamic projections and layout-dependent
paths that lack stable field identities must widen to a conservative prefix.
The loan inventory must cover the resolved storage on each incoming path.
This uses the control target premise established by [ControlMap](../ControlMap.lean).

A length bound reads the index and the slice descriptor. Replacing the
descriptor kills that bound while the index stays initialized. A write to
an independent storage region can leave the bound intact. The descriptor's
storage and its referent are distinct inputs to the analysis.

The call model consumes the checked summary interface identified by
`src/check/kernel/mutations.vva` at `e4750aa4ea`. It binds each effect of
the selected function to the corresponding argument and aggregate reference
leaf. The invalidation footprint counts writes and conservatively counts
extraction as a write. Alias escape is a separate effect. A checked empty
summary supplies an empty footprint. Missing summary or unresolved bindings
for a writing effect refuse the transfer. The theorem assumes that checked
summaries cover their bodies and normalized input leaves. It proves the
consumer's substitution and invalidation, including all resolved
alternatives. Recursive summary inference, authenticated import construction
and the backedge fact-state rule are separate obligations.

The [fixture](controls.vva) writes through an aggregate-held loan and
replaces a slice descriptor between two uses of the same index. The checked
IR binds the actual loans, writes, descriptor, argument slots and callee
numbers. The control redirects the selected call from function 2 to function
3 at offset 5. Both helpers write the right field. Function 3 also writes
and restores the left field. Both helpers and the other call remain in the
bundle. The Lean frame certificate accepts the original and refuses the
redirected call. The frame verdict concerns the write event. Both engines
return `91094` on each program. The fixture computes summaries from the
small checked helper bodies in Lean. Production scalar-fact invalidation
does not yet consume this resolved-place proof.
