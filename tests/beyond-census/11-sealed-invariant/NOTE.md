# Sealed owner invariants

Closest Rust: `mod gauge { pub struct Percent { value: u8 } ... }`. Every function in
`gauge` can construct or write the representation. These specimens ask whether the
representation can be limited to the type's own methods. The kernel refuses both
twins because their free functions are outside the nominal declaration's member set.
