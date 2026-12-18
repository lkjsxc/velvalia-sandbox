# One-body warm re-check protocol

Run from the checkout with a bootstrapped native producer and GNU `time`,
`timeout`, Bash and `jq` available:

```sh
TMPDIR=/dev/shm bash bench/compiler-warm-check.sh target/velvalia bb4bc3ae
```

The second argument selects the source revision and defaults to `HEAD`. The
harness copies the producer and extracts `src/`, `library/` and the native
document example from that revision into private scratch space. All edits,
stores and the ephemeral store key live in scratch. Compiler digest and source
revision appear above the table. The store's 2 GiB disk quota accommodates
semantic snapshots for both compiler variants. It sets no process memory cap.

## Specimens and order

1. Check `examples/document_tree/main.vva` with ordinary `check`. In the
   implementation of `Component::lay_out` for `Heading`, change the two-byte
   heading prefix from `# ` to `> `. The separately run control changes only
   the trait's `lay_out` authority ceiling from empty to `stdout_write`.
2. Repeat on the same document code with `check-units`. Move the original
   `main` to `app`, and export `revise` from `revision` for `app` to call.
   `revision` retains the trait, its implementations, dyn construction and
   traversal. The manifest declares `app=revision`. The measured boundary is
   between the revision algorithm and its output caller.
3. Check `src/main.vva` with ordinary `check`. In `check::driver::Stats::finish`,
   change the emitted JSON route label from `compiler` to `frontend`. The
   edit preserves the literal length, the method contract and the caller.
   The compiler is checked as its authored root, with all its source modules.
4. Change the integer literal in the generic method `Counter::count<T>`.
   Check that the warmed store still takes the full elaboration path. Repeat
   with a plain method whose argument type is fixed to the same `()`.
5. For each method repeat the edit with its sole call replaced by a field
   read. Compare the two complete exports, require only `probe` in the IR and
   verify that it is rechecked. A type error in the uncalled method must still
   refuse at its definition both with the warmed store and with storage disabled.

Each route checks the baseline into an empty store, checks the unchanged
baseline again, overwrites the same source path with the body edit and checks
it against the warmed baseline store. It then checks the exact edited input
in a separate empty store. For the document control, the script restores the
original body and applies the independent ceiling edit, then checks that
input once against the warmed store and once against an empty store. Each
cell is one invocation. OS file cache stays in its observed state. There is
one compiler process at a time. A 900 s watchdog stopped an untimed compiler
index build on the shared host. Index builds now allow 2,400 s each, adjustable
with `VELVALIA_WARM_INDEX_TIMEOUT_SECONDS`. Measured checks retain the 900 s
watchdog. GNU `time` records wall time and peak process RSS. The table includes all three
load-average windows immediately before and after each sample.

The driver reports fresh and reused frontend definitions, concrete functions
constructed by the frontend, files parsed and reused, and independent IR body
checks. The full definition count includes resolved library declarations.
A definition can produce zero or several concrete bodies. Subtracting IR
body counts from definition counts cannot measure unused methods. The script
compares the demanded and uncalled method on the same root.

Each invocation starts a new process. Only a previously checked program
in the same process can supply a whole-program body proof. For each admitted
ordinary check, `checked_rechecked` must match the complete exported IR
function count and both `checked_local_reused` and `checked_reused` must be
zero. A refused program has no admitted body count.

For each ordinary root, the harness warms a separate store with an `ir` export
of the baseline, then exports the edited bytes against that store and with
`--no-store`. It requires byte-identical IR and confirms that the warmed export
elaborates as many fresh definitions as the warmed check. It matches each
demanded method by its encoded declaration origin and requires at least one
changed instruction in that body. All other bytes must match. An unused
method edit must leave every byte unchanged.

The unit route reports authenticated units checked and reused. The manifest
has two units. Changing `revision` requires it to be checked, so a single
fresh check and a single reuse identify `revision` and `app`
respectively. A dash means the command did not produce that count or phase.
`frontend_ms` sums loading/parsing, resolution, typing and IR construction
for ordinary checks, and loading plus elaboration for `check-units`.
`checker_ms` is the reported IR checker or unit checker phase. These are
instrumented phase timings, separate from process wall time.

## Authority and execution controls

For each admitted baseline and edit, build an authenticated semantic
snapshot and issue `query --kind authority` pinned to that snapshot. Compare
the checked authority fact lines byte for byte for `revise` and `main` in
the document and `check::driver::main` and `main` in the compiler. Snapshot
headers identify different input versions.

The document must match the committed output in the baseline on the native
and interpreter engines. The edited output replaces only the heading marker
in that oracle. Both variants also run as linked unit builds. The ceiling
control must refuse in `revise` through the `lay_out` dynamic slot on both
execution routes, ordinary check and index, and unit check and build. The
refused index and link must leave no output artifact. The compiler help
probe runs the indexed native artifact and the independently exported IR
through the interpreter. It checks identical help text on both engines and
looks for the variant's route label in the emitted JSON.

The check timings exclude IR exports, index construction and execution controls.
Compare producer binaries on the same host with the same source revision and
scratch filesystem. The load windows show contention during each sample.
