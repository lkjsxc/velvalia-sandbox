# Preconditions discharged before publication

The wrapper's `input.len() >= 4usize` proves the call to `prefix(input, 4usize)`.
A two-byte frame and a wrapper with an unconstrained parameter both fail at
their calls. The latter still fails when its current caller supplies enough bytes.
Rust accepts both twins and checks slice bounds when the call executes.
