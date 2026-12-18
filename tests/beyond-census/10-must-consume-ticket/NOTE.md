# Must-consume values

Closest Rust: `#[must_use] struct Hold`. `#[must_use]` warns only for an unused expression
result; dropping a bound value, an early `return`, or `drop(hold)` is silent. Linear types
are not expressible in Rust. Since successor `81c60652f` (sealed owners and must-consume
obligations), both twins are refused with `E_OBLIGATION` ("live must-consume obligation").
The obligation calculus needs one private non-Copy payload, so `Hold` carries `Box<i64>`.
