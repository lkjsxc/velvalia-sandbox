# Provider upgrades refused by an unchanged client

Closest Rust: a client crate calling `archive::store(dir: &Path, ...)` from a dependency.
`cargo update` to a provider that deletes or reads other files in that directory builds and
ships: nothing in the client can pin what a dependency does with a path. Here the client pins
`#[authority(directory_open, file_write, file_close)]` on its saving path; each provider
version is rebuilt as a separate authenticated unit with the same store and output. The
pruning and read-back providers are refused by the client's ceiling and the previous
executable is kept; a benign refactor (`control-refactor`) is accepted.

Finding: `Directory.create` is charged as `directory_open`; the vocabulary does not separate
creating a file from opening one for reading, so read-back is caught only by `file_read`.

The pruning provider is reported at its first forbidden operation, `directory_close` (the
remove path opens and closes a descendant directory handle), not at `directory_remove`.
