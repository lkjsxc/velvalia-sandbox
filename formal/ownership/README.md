# Disjoint ownership models

Run `LEAN=/path/to/lean bash formal/check-ownership.sh` with Lean 4.19.0 and a
bootstrapped compiler. Set `VELVALIA_COMPILER` to select a different binary.
The runner checks the proof axioms, exercises closed controls, and recompiles
four altered decisions against their named counterexamples. It quotes the
entire checked or refused fixture file and binds function-table index, numeric
instruction offset, and operands for the modeled points. The production checker
and both engines independently check the fixture verdicts. Logs and quoted
files stay under `target/formal-ownership.*`.

- [Disjoint selection](../DisjointSelection.lean) checks distinct, in-bounds
  indices before returning a split. [Live partition paths](../SplitPartitions.lean)
  prove that opposite children at the first different edge are disjoint under
  guarded acquisition. The live inventory includes descendants retained in
  scoped effects. A trap at the index guard exposes neither child.
- [Pair transport](../PairTransport.lean) checks a simultaneous pair of
  distinct mutable result holders and the same exclusive input leaf. Each
  normal return checks all alternatives of both holders. A differing field
  separates by resolved field coordinates. An opposite split side separates
  by the live-event proof. At the caller, the two minted sides extend the
  mapped actual prefix on a fresh site. Side labels follow declaration order,
  which can differ from field order in emitted IR.
- [Affine array slots](../AffineSlots.lean) separates the live array shell
  from its remaining payloads. Typed fixed-slot moves and refills update one
  slot. Conditional cleanup accounts for whichever payloads survive, and
  normal return requires the owner shell to be discharged, including at
  length zero. At a join, possible moves accumulate and definite moves
  intersect. Refill requires definite absence.

The proof transcribes the intrinsic and return cases in
[`check_function_body`](../../src/check/kernel.vva), field-path overlap,
`access`, `merge` and `forget` for slot state, and the contract, freshness and
instantiation checks in [`separation.vva`](../../src/check/kernel/separation.vva).
It also uses the production interpreter's pre-selection guard as the reference
for the flat-index cases. The emitted fixtures pin selected sites. The raw twins
bind local operands and rule verdicts on small straight-line examples.

The models take type-checked operations, resolved aliases, faithful logical
field layouts, a complete live-path inventory, and the mapped actual owner's
containment relation as inputs. The slot fragment covers one local array with
flat affine payloads that permit structural cleanup. It models effects that
block access, branch joins, and normal exits. Native bytes, allocation failures
after successful selection, custom destructor ordering, unwind, and arbitrary
control-flow translation are outside the proof.
