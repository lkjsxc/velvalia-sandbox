fn run() -> i64 {
    let mut values = Vec::from([40i64]);
    values[0] += 2i64;
    assert_eq!(values[0], 42i64);
    values[0]
}
fn main() { println!("{}", run()); }
