fn release<T>(value: T) { let _held = value; }
fn run() -> i64 { release(0i64); 42i64 }
fn main() { println!("{}", run()); }
