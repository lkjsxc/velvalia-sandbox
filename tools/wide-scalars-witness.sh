#!/bin/bash
# Optional Rust oracle. The required native gate uses fixed IR fixtures instead.
set -eu
if [ "$#" -gt 2 ]; then
    printf 'usage: %s [COMPILER [RUSTC]]\n' "$0" >&2
    exit 2
fi
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
# Keep the rustc basename when rustup supplies a symlink to its proxy.
witness_rustc=$(command -v -- "${2:-rustc}")
witness_rustc=$(realpath -s "$witness_rustc")
work=$(mktemp -d target/wide-scalars-witness.XXXXXX)
trap 'rm -rf "$work"' EXIT
cp "$compiler" "$work/compiler"
compiler=$(realpath "$work/compiler")
cat > "$work/oracle.rs" <<'RUST'

struct Body { locals: Vec<String>, code: String, line: usize }
impl Body {
    fn new(line: usize) -> Self { Self { locals: Vec::new(), code: String::new(), line } }
    fn local(&mut self, ty: usize) -> usize { let n=self.locals.len(); self.locals.push(format!("local v{n} {ty} let")); n }
    fn emit(&mut self, text: String) { self.code.push_str(&format!("@{}:1 {text}\n",self.line)); }
    fn scalar(&mut self, ty:usize,value:u64)->usize { let n=self.local(ty);self.emit(format!("int {n} {}",value as i64));n }
    fn cast(&mut self,ty:usize,src:usize)->usize {let n=self.local(ty);self.emit(format!("intrinsic {n} cast {src}"));n}
    fn binary(&mut self,ty:usize,op:&str,left:usize,right:usize)->usize {let n=self.local(ty);self.emit(format!("binary {n} {op} {left} {right}"));n}
    fn wide(&mut self,ty:usize,value:u128)->usize {
        let raw=self.scalar(4,value as u64);let low=self.cast(ty,raw);
        let raw=self.scalar(4,(value>>64) as u64);let high=self.cast(ty,raw);
        let amount=self.scalar(ty,64);let high=self.binary(ty,"<<",high,amount);
        self.binary(ty,"|",high,low)
    }
    fn text(self)->String {format!("fn case{} 0 0\n{}\n{}endfn\n",self.line,self.locals.join("\n"),self.code)}
}
fn case(line:usize,row:&str)->String {
    let fields:Vec<&str>=row.split('\t').collect();let kind=fields[0];let op=fields[1];
    let a:u128=fields[2].parse().unwrap();let b:u128=fields[3].parse().unwrap();let expected:u128=fields[4].parse().unwrap();
    let ty=if kind.starts_with('I')||kind=="FI" {8} else {7};let mut f=Body::new(line);
    let (actual,wanted)=if kind=="FU"||kind=="FI" {
        let bits=f.scalar(4,a as u64);let float=f.local(6);f.emit(format!("intrinsic {float} f64_from_bits {bits}"));
        let actual=f.cast(ty,float);let wanted=f.wide(ty,expected);(actual,wanted)
    } else if kind=="UF"||kind=="IF" {
        let input=f.wide(ty,a);let float=f.cast(6,input);let actual=f.local(4);f.emit(format!("intrinsic {actual} f64_to_bits {float}"));
        let wanted=f.scalar(4,expected as u64);(actual,wanted)
    } else if kind.ends_with('~') {
        let input=f.wide(ty,a);let actual=f.local(ty);f.emit(format!("unary {actual} {op} {input}"));let wanted=f.wide(ty,expected);(actual,wanted)
    } else {
        let left=f.wide(ty,a);let right=f.wide(ty,b);let result=if kind.ends_with('B') {1} else {ty};
        let actual=f.binary(result,op,left,right);let wanted=if result==1 {f.scalar(1,expected as u64)}else{f.wide(ty,expected)};(actual,wanted)
    };
    let equal=f.binary(1,"==",actual,wanted);let assertion=f.local(0);f.emit(format!("intrinsic {assertion} assert {equal}"));f.emit(format!("return {assertion}"));f.text()
}

use std::io::Write;
fn main() {
    let mut out = Vec::<u8>::new();
    let mut cases = vec![0u128,1,2,3,63,64,65,127,128,255,u64::MAX as u128,(1u128<<64),
        (1u128<<64)+1,(1u128<<127)-1,1u128<<127,(1u128<<127)+1,u128::MAX];
    for shift in [52,53,63,64,75,76,116,126,127] {
        for delta in [0u128,1,2,3,511,512,1023,1024,2047,2048,4095,4096] {
            cases.push((1u128<<shift).wrapping_add(delta));
            cases.push((1u128<<shift).wrapping_sub(delta));
        }
    }
    let mut seed=0x06caef1375b9d284u64;
    for _ in 0..40 {seed=seed.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);let lo=seed;seed=seed.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);cases.push(((seed as u128)<<64)|lo as u128);}
    for (index,&a) in cases.iter().enumerate() {
        let b=cases[(index*71+11)%cases.len()]; let sa=a as i128;let sb=b as i128;
        for (op,v) in [("wrapping_add",a.wrapping_add(b)),("wrapping_sub",a.wrapping_sub(b)),("wrapping_mul",a.wrapping_mul(b)),("&",a&b),("|",a|b),("^",a^b)] {writeln!(out,"U\t{op}\t{a}\t{b}\t{v}").unwrap();}
        for (op,v) in [("+",a.checked_add(b)),("-",a.checked_sub(b)),("*",a.checked_mul(b)),("/",a.checked_div(b)),("%",a.checked_rem(b))] {if let Some(v)=v {writeln!(out,"U\t{op}\t{a}\t{b}\t{v}").unwrap();}}
        for (op,v) in [("+",sa.checked_add(sb)),("-",sa.checked_sub(sb)),("*",sa.checked_mul(sb)),("/",sa.checked_div(sb)),("%",sa.checked_rem(sb))] {if let Some(v)=v {writeln!(out,"I\t{op}\t{a}\t{b}\t{}",v as u128).unwrap();}}
        for (op,u,s) in [("<",a<b,sa<sb),("<=",a<=b,sa<=sb),(">",a>b,sa>sb),(">=",a>=b,sa>=sb),("==",a==b,sa==sb),("!=",a!=b,sa!=sb)] {
            writeln!(out,"UB\t{op}\t{a}\t{b}\t{}",u as u8).unwrap();writeln!(out,"IB\t{op}\t{a}\t{b}\t{}",s as u8).unwrap();
        }
        let shift=[0,1,31,32,63,64,65,95,96,126,127][index%11];
        for (op,u,s) in [("<<",a<<shift,sa<<shift),(">>",a>>shift,sa>>shift)] {writeln!(out,"U\t{op}\t{a}\t{shift}\t{u}").unwrap();writeln!(out,"I\t{op}\t{a}\t{shift}\t{}",s as u128).unwrap();}
        writeln!(out,"U~\t!\t{a}\t0\t{}",!a).unwrap();writeln!(out,"I~\t!\t{a}\t0\t{}",(!sa) as u128).unwrap();
        if let Some(v)=sa.checked_neg() {writeln!(out,"I~\t-\t{a}\t0\t{}",v as u128).unwrap();}
        writeln!(out,"UF\tcast\t{a}\t0\t{}",(a as f64).to_bits()).unwrap();writeln!(out,"IF\tcast\t{a}\t0\t{}",(sa as f64).to_bits()).unwrap();
    }
    let mut floats=vec![0u64,1,1u64<<63,0x7ff0000000000000,0xfff0000000000000,0x7ff8000000000000,0xfff0000000000001,0x3fefffffffffffff,0xbfefffffffffffff];
    for e in [0u64,1,1022,1023,1074,1075,1086,1087,1138,1139,1149,1150,1151,2046] {for frac in [0u64,1,2,0x7ffffffffffff,0xffffffffffffe,0xfffffffffffff] {floats.push((e<<52)|frac);floats.push((1u64<<63)|(e<<52)|frac);}}
    for bits in floats {let f=f64::from_bits(bits);writeln!(out,"FU\tcast\t{bits}\t0\t{}",f as u128).unwrap();writeln!(out,"FI\tcast\t{bits}\t0\t{}",(f as i128) as u128).unwrap();}

    let rows=String::from_utf8(out).unwrap();let rows:Vec<&str>=rows.lines().collect();
    let mut ir=String::from("velvalia-ir 1\ntype \"()\" unit\ntype bool bool\ntype i32 int 32 signed\ntype i64 int 64 signed\ntype usize int 64 unsigned\ntype u8 int 8 unsigned\ntype f64 f64\ntype u128 int 128 unsigned\ntype i128 int 128 signed\n");
    for (index,row) in rows.iter().enumerate() {ir.push_str(&case(index+1,row));}
    ir.push_str("fn main 0 2\n");for index in 0..rows.len(){ir.push_str(&format!("local c{index} 0 let\n"));}ir.push_str("local answer 2 let\n");
    for index in 0..rows.len(){ir.push_str(&format!("@1 call {index} {index}\n@1 drop {index}\n"));}
    ir.push_str(&format!("@1 int {} 42\n@1 return {}\nendfn\n",rows.len(),rows.len()));
    std::fs::write(std::env::args().nth(1).expect("output IR path"),ir).unwrap();println!("{}",rows.len());
}
RUST
count=
for mode in on off; do
    if [ "$mode" = on ]; then assertion=yes; else assertion=no; fi
    for optimization in 0 3; do
        "$witness_rustc" --edition=2021 -C opt-level="$optimization" -C debug-assertions="$assertion" -C overflow-checks="$assertion" "$work/oracle.rs" -o "$work/oracle"
        observed=$("$work/oracle" "$work/$mode-$optimization.vvair")
        if [ -z "$count" ]; then count=$observed; cp "$work/$mode-$optimization.vvair" "$work/matrix.vvair"; fi
        [ "$observed" = "$count" ]
        cmp "$work/matrix.vvair" "$work/$mode-$optimization.vvair"
    done
done
# Serialized IR already contains its selected overflow behavior; source cfg
# flags are inapplicable here. The four Rust configurations must agree first.
for engine in native interpreter; do
    "$compiler" run "$work/matrix.vvair" --engine "$engine" --no-store > "$work/result"
    [ "$(cat "$work/result")" = 42 ]
done
printf 'ok wide scalar Rust witness: %s values, four Rust configurations, two IR engine routes\n' "$count"
