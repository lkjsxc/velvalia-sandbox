fn configured(x: i64) -> i64 { assert!(x >= 0); x }
fn raw_parameter(r#type: i64) -> i64 { assert_eq!(r#type, 2); r#type }
fn precedence(a: i64, b: i64, flag: bool) -> i64 { assert_eq!(a < b, flag); 0 }
fn minimum(value: i64) -> i64 { assert_eq!(value, i64::MIN); value }
fn scalar_beside_view(_view: &str, x: i64) -> i64 { assert!(x >= 0); x }
fn run() -> i64 {
    fn nested(value: i64) -> i64 { assert_eq!(value, 40); value }
    if minimum(i64::MIN) != i64::MIN { return 0; }
    configured(nested(40)) + raw_parameter(2) + precedence(1, 2, true) + scalar_beside_view("unused", 0)
}
fn main() { println!("{}", run()); }
