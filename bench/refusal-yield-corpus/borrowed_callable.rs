fn render(value: i64) -> String {
    let arguments = format_args!("{value}");
    format!("{arguments}")
}
fn run() -> i64 { assert_eq!(render(42i64), "42"); 42i64 }
fn main() { println!("{}", run()); }
