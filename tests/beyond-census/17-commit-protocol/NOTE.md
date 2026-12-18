# Protocol completion on every path

Closest Rust: a transaction guard type with `#[must_use]`. A refactor to `?` drops an
open batch on the error path without complaint; Drop-based rollback is implicit and cannot
be required to be an explicit decision. A linear `Batch` would make commit-or-rollback a
checked obligation on every exit, including `?`. `Batch::record(&mut self, v)` pushes into
the attached vector and leaves the obligation on the batch. The right program commits or
rolls the batch back. The `?` twin uses the same borrowed update and is refused with
`E_OBLIGATION` because its error path leaves a live batch.

Run `bash tools/linear-sealed-test.sh target/velvalia` for the raw IR and
source controls. To replay the two checker deletions, use a separate
worktree and rebuild after each change to `check_shape`. Remove the
`VecPush` opcode test for the first build, and remove the receiver equality
`args[0usize] == *dst` for the second. The first build admits
`replace-payload` and still refuses `wrong-push-receiver`. The second admits
`wrong-push-receiver` and still refuses `replace-payload`. The test script
retains the generated IR when either deletion causes it to fail.
