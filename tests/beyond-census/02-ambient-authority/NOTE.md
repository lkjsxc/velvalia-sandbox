# No ambient authority

Closest Rust: the same `count_lines`. Any Rust function, in any dependency, may call
`std::fs`, `std::env`, `std::net` or `std::process`; the type system cannot refuse it, and
`cargo` cannot either. velvalia has no ambient I/O: every effect is an owned capability
that flows from the entry's grant manifest, so all four twins are refused at check.
