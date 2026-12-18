use std::io::{Stdout, Write};
fn bounded(out: &mut Stdout) -> i64 { let _ = out.write_all(b""); 42i64 }
fn run() -> i64 {
    let mut out = std::io::stdout();
    bounded(&mut out)
}
fn main() { println!("{}", run()); }
