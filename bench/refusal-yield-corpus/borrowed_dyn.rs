trait Value { fn value(&self) -> i64; }
struct Number { value: i64 }
impl Value for Number { fn value(&self) -> i64 { self.value } }
fn bounded(value: &dyn Value) -> i64 { value.value() }
fn run() -> i64 { let value = Number { value: 42i64 }; bounded(&value) }
fn main() { println!("{}", run()); }
