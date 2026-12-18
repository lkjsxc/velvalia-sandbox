struct Counter { value: i64 }
trait Value { fn value(&self) -> i64; }
impl Counter {
    fn add(&mut self, amount: i64) { self.value += amount; }
}
impl Value for Counter {
    fn value(&self) -> i64 { self.value }
}
fn identity<T>(value: T) -> T { value }
fn run() -> i64 {
    let mut counter = Counter { value: identity(40i64) };
    counter.add(2i64);
    counter.value()
}
fn main() { println!("{}", run()); }
