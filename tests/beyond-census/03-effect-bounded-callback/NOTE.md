# Effect-bounded callbacks

Closest Rust: `fn best<F: FnMut(&[u8]) -> i64>(text: &[u8], score: F) -> i64`, or the same
with `&dyn Fn`. Fn bounds constrain only argument and result types, so a closure that logs,
writes files or opens sockets satisfies them. velvalia checks the ceiling for each
monomorphic instance (`wrong-logging-closure`) and attaches an operation set to erased
callable types, `&fn[](...)`, charged by the target's declared contract even when today's
body is silent (`wrong-erased-callable`).
