# Range errors before publication

Closest Rust: `fn price(seats: u16, cents: u16) -> u16 { seats * cents }`. rustc's
`arithmetic_overflow` lint sees only constant expressions; this call panics in debug builds
and wraps to 24464 in release. velvalia refuses the narrow call with `E_OVERFLOW`
at 9:17 and identifies the product at 7:43 and its operands. In the right program,
widening both operands to `u32` gives 90,000 on both engines.
