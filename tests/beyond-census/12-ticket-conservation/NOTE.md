# Conservation of linear values in containers

Closest Rust: `Vec<Job>` with a `#[must_use]` Job. `truncate`, `clear` or simply letting the
Vec go out of scope drops pending jobs; Rust cannot state that every element leaves through
`serve`. The velvalia checker admits transfers through `push` and `pop`. The
drain loop observes `None` from the exact queue before dropping it. Abandoning
the queue leaves a live obligation, and `truncate` uses a library operation
that borrows the elements through an unsupported callback.
