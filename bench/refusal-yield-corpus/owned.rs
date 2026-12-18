struct Payload { _text: String, value: i64 }
struct Number { value: i64 }
trait Value { fn get(&self) -> i64; }
impl Value for Payload { fn get(&self) -> i64 { self.value } }
fn owned(value: i64) -> Payload {
    assert!(value >= 0);
    Payload { _text: String::from("owned"), value }
}
fn opaque(value: i64) -> impl Value {
    assert!(value >= 0);
    Payload { _text: String::from("opaque"), value }
}
const fn fixed(value: i64) -> Number {
    assert!(value == 2);
    Number { value }
}
fn run() -> i64 { owned(20).value + opaque(20).get() + fixed(2).value }
fn main() { println!("{}", run()); }
