# Disjoint footprints

Closest Rust: `let (a, c) = (&mut cells[0], &mut cells[2]);` is refused (E0499); Rust needs
`split_at_mut` or `get_disjoint_mut`, which check distinctness at run time and panic or
return an error for equal indices. The beyond-Rust program is the right one: distinct constant
slots admitted statically, while the same-slot twin stays refused. velvalia provides
`disjoint_mut` with a checked distinctness test and can carry those loans in ordinary
returns. The dynamic-index twin still receives `E_BORROW`, and the
[out-of-bounds literal](../../conformance/disjoint_loans/literal_out_of_bounds.vva)
traps on both engines.

Export the checked source IR with
`target/velvalia ir tests/beyond-census/16-disjoint-loans/right.vva --no-store -o target/row16.vvair`.
The two borrows use `field 0` and `field 2` of the same array local. The final
reads use `index` projections.
