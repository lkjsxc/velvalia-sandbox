# Dyn slot promises

Closest Rust: `trait Scorer { fn score(&self, input: &[u8]) -> i64; }` with a
`Vec<Box<dyn Scorer>>`. A Rust plugin may own a handle and use it in `score` or in `Drop`;
trait methods carry no effect contract an implementation must meet. velvalia checks each
implementation against the trait method's declared ceiling (`wrong-impl-exceeds-slot`) and
each owned dyn witness's cleanup against its drop promise (`wrong-smuggled-stdout`).
