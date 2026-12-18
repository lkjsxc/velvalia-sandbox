fn increment(mut x: i64) -> i64 {
    let original = x;
    x += 1;
    assert!(x > original);
    x
}
fn flip(flag: bool) -> bool { !flag }
fn recurse(n: i64) -> i64 {
    assert!(n >= 0);
    let result = if n == 0 { 0 } else { recurse(n - 1) + 1 };
    assert_eq!(result, n);
    result
}
fn early(x: i64) -> i64 {
    assert!(x >= 0);
    assert!(x <= 100);
    let result = if x < 10 { 10 } else { x };
    assert!(result >= x);
    assert!(result <= 100);
    result
}
fn unit() {}
fn bounds(low: i64, high: i64) -> bool {
    assert!(low < high);
    let result = low < high;
    assert!(result);
    result
}
fn run() -> i64 {
    unit();
    assert!(flip(false));
    assert!(!flip(true));
    assert!(bounds(i64::MIN, i64::MAX));
    assert_eq!(recurse(12), 12);
    assert_eq!(early(1), 10);
    assert_eq!(early(42), 42);
    increment(41)
}
fn main() { println!("{}", run()); }
