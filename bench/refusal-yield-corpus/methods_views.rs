struct Gate;
impl Gate {
    fn prefix<T>(self, input: &[T], count: usize) -> &[T] {
        assert!(count <= input.len());
        let result = &input[..count];
        assert_eq!(result.len(), count);
        result
    }
    fn text(self, input: &str) -> &str {
        assert_eq!(input.len(), 4usize);
        input
    }
}
fn run() -> i64 {
    let units = [(), (), ()];
    assert_eq!(Gate.prefix::<()>(&units, 2usize).len(), 2usize);
    assert_eq!(Gate.text("é\0x").len(), 4usize);
    42
}
fn main() { println!("{}", run()); }
