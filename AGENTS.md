# velvalia

Read [status](docs/status.md) first, then inspect Git and running jobs.
Read the matching section of [compiler rules](docs/compiler-rules.md) before changing a subsystem.

velvalia is an AI-native general-purpose language. Agents directly understand,
query and change semantic structure at Chromium scale. One self-reproducing
binary, checked IR and capabilities for every effect make that independently
verifiable. Applications are test specimens.

The checked velvalia IR is the single trust boundary. Producers are untrusted.
Keep the checker independent of elaboration and the interpreter independent of
the checker and backend. Recheck optimizer output and discard it on rejection.
Native emission assumes only checked IR and the sealed runtime interface.
The current IR represents views in locals, parameters, results and view aggregates.
Name the ecosystem velvalia, its representation velvalia IR, and its files .vva
and .vvair. Use ir/interpreter/backend in code, velvalia for commands, and
VELVALIA_* variables. IR text starts with `velvalia-ir 1`.

Keep representation limits explicit and adapt to allocation refusal. Report located
allocation and stack traps. Explain tool, cache, test and host limits at the layer
that owns them. Base defaults on how the tool is used and make operational limits
configurable where appropriate. Size parallel jobs to available host capacity.
Keep heap and stack exhaustion controls and clean up your own processes.

Text remains the stored projection. Storing structure requires the owner's decision.
Choose source forms for the concepts they express. Use the optional Rust witness
for shared semantics. Prefer ordinary forms that lower through existing IR or
library rules. Review additions to trusted semantics explicitly.
Use English by default in public project docs and the audience's language in
discussion and handoffs. Choose development tools, including Python and Perl,
by suitability and maintainability. Track proof sources, focused fixtures and
reproduction instructions with the code. Store large raw captures externally.

Use an isolated worktree based on current main. Preserve .generation-one, other
worktrees, running services and their data. Use one active implementation.
Keep compatibility work proportional to concrete users, stored data or published
consumers that need a migration. Review new targets or execution hosts against
their semantic and trust contracts. Publish through `.github/workflows/release.yml`.

For documentation-only changes, check the affected links, commands and diff.
For compiler changes, run `tools/handoff-check.sh COMPILER [BASELINE]` as applicable,
check harness closure when its inputs change, and verify the stored-seed fixed
point for bootstrap-affecting landings. Run a local full gate when qualification
or diagnosis calls for it. Watch the hosted check for the exact landing commit.
During bootstrap, keep `target/velvalia` idle so the seed bridge can replace the
ELF without ETXTBSY.
Compiler source may use only the stored seed's embedded library surface.

Prefix compiler gateway IDs with compiler- and recover uncertain operations before
retrying. The compiler integration owner lands on main. Programs owns its
worktree and the Programs section in status. Recheck upstream and publish
fast-forward changes with exact-commit CI.

Keep guidance concise. Record decisions in direction, current results and next
actions in status, and contracts in docs/ir.md and docs/language.md. Keep
optimization results in docs/optimization-ledger.md and link detailed evidence
from its owning topic.

Bind witnesses to emitted IR, numeric sites and native bytes. Resolve aliased origins.
Audit decoder effects on incoming edges. State file, lifetime, entry and ISA assumptions.
Bind body reuse to projections and native reuse to layouts and relocations.
Prove owner exits and trap state.
