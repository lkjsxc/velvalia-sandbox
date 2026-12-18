# Effect ceiling on a pure parser

Closest Rust: `fn parse(text: &[u8]) -> Vec<(Vec<u8>, Vec<u8>)>`. Rust has no effect
system: adding `eprintln!` to `parse`, or to a helper it calls, compiles silently, and no
signature or attribute can state "this function and its callees perform no I/O".
`#[authority()]` is checked over the body, every transitive callee and cleanup; the twins
thread a stream into the parser directly (`wrong-trace`) or two calls away (`wrong-transitive`).
