# Seeded source edits. Each begin/end pair starts from the unedited fixture.
begin 'authority' 'empty-stderr' 'empty' 'Log vector construction to stderr inside empty ceiling'
lk 'pub fn main() -> i64 {' 'pub fn main(mut world: World) -> i64 { let mut error = world.stderr(); let _ = error.write(b"debug\n"); '
rs 'fn run() -> i64 {' 'fn run() -> i64 { let mut error = std::io::stderr(); let _ = std::io::Write::write_all(&mut error, b"debug\n"); '
end

begin 'authority' 'methods-add-stderr' 'methods' 'Log from an empty-ceiling method'
lk 'fn add(&mut self, amount: i64) {' 'fn add(&mut self, amount: i64, error: &mut Stderr) { let _ = error.write(b"debug\n");'
lk 'pub fn main() -> i64 {' 'pub fn main(mut world: World) -> i64 { let mut error = world.stderr();'
lk 'counter.add(2i64)' 'counter.add(2i64, &mut error)'
rs 'fn add(&mut self, amount: i64) {' 'fn add(&mut self, amount: i64, error: &mut std::io::Stderr) { let _ = std::io::Write::write_all(error, b"debug\n");'
rs 'fn run() -> i64 {' 'fn run() -> i64 { let mut error = std::io::stderr();'
rs 'counter.add(2i64)' 'counter.add(2i64, &mut error)'
end

begin 'authority' 'borrowed_dyn-stderr' 'borrowed_dyn' 'Log before bounded dyn dispatch in empty-ceiling main'
lk 'pub fn main() -> i64 {' 'pub fn main(mut world: World) -> i64 { let mut error = world.stderr(); let _ = error.write(b"debug\n"); '
rs 'fn run() -> i64 {' 'fn run() -> i64 { let mut error = std::io::stderr(); let _ = std::io::Write::write_all(&mut error, b"debug\n"); '
end

begin 'authority' 'render-stderr' 'borrowed_callable' 'Log from empty-ceiling render'
lk 'fn render(value: i64) -> String {' 'fn render(value: i64, error: &mut Stderr) -> String { let _ = error.write(b"debug\n");'
lk 'pub fn main() -> i64 {' 'pub fn main(mut world: World) -> i64 { let mut error = world.stderr();'
lk 'render(42i64)' 'render(42i64, &mut error)'
rs 'fn render(value: i64) -> String {' 'fn render(value: i64, error: &mut std::io::Stderr) -> String { let _ = std::io::Write::write_all(error, b"debug\n");'
rs 'fn run() -> i64 {' 'fn run() -> i64 { let mut error = std::io::stderr();'
rs 'render(42i64)' 'render(42i64, &mut error)'
end

begin 'authority' 'release-stderr' 'generic_good' 'Log from empty-ceiling generic release'
lk 'fn release<T>(value: T) {' 'fn release<T>(value: T, error: &mut Stderr) { let _ = error.write(b"debug\n");'
lk 'pub fn main() -> i64 {' 'pub fn main(mut world: World) -> i64 { let mut error = world.stderr();'
lk 'release(0i64)' 'release(0i64, &mut error)'
rs 'fn release<T>(value: T) {' 'fn release<T>(value: T, error: &mut std::io::Stderr) { let _ = std::io::Write::write_all(error, b"debug\n");'
rs 'fn run() -> i64 {' 'fn run() -> i64 { let mut error = std::io::stderr();'
rs 'release(0i64)' 'release(0i64, &mut error)'
end

begin 'authority' 'effect-stderr' 'effect' 'Log from stdout-only function'
lk 'fn bounded(out: &mut Stdout) -> i64 {' 'fn bounded(out: &mut Stdout, error: &mut Stderr) -> i64 { let _ = error.write(b"debug\n");'
lk 'bounded(&mut out)' 'let mut error = world.stderr(); bounded(&mut out, &mut error)'
rs 'fn bounded(out: &mut Stdout) -> i64 {' 'fn bounded(out: &mut Stdout, error: &mut std::io::Stderr) -> i64 { let _ = error.write_all(b"debug\n");'
rs 'bounded(&mut out)' 'let mut error = std::io::stderr(); bounded(&mut out, &mut error)'
end

begin 'authority' 'increment-stderr' 'values' 'Log from empty-ceiling arithmetic'
lk 'fn increment(mut x: i64) -> i64 {' 'fn increment(mut x: i64, error: &mut Stderr) -> i64 { let _ = error.write(b"debug\n");'
lk 'fn main() -> i64 {' 'fn main(mut world: World) -> i64 { let mut error = world.stderr();'
lk 'increment(41)' 'increment(41, &mut error)'
rs 'fn increment(mut x: i64) -> i64 {' 'fn increment(mut x: i64, error: &mut std::io::Stderr) -> i64 { let _ = std::io::Write::write_all(error, b"debug\n");'
rs 'fn run() -> i64 {' 'fn run() -> i64 { let mut error = std::io::stderr();'
rs 'increment(41)' 'increment(41, &mut error)'
end

begin 'authority' 'owned-stderr' 'owned' 'Log ownership construction without a ceiling'
lk 'fn main() -> i64 {' 'fn main(mut world: World) -> i64 { let mut error = world.stderr(); let _ = error.write(b"debug\n"); '
rs 'fn run() -> i64 {' 'fn run() -> i64 { let mut error = std::io::stderr(); let _ = std::io::Write::write_all(&mut error, b"debug\n"); '
end

begin 'authority' 'extra-stderr' 'extra' 'Log configuration without a ceiling'
lk 'fn main() -> i64 {' 'fn main(mut world: World) -> i64 { let mut error = world.stderr(); let _ = error.write(b"debug\n"); '
rs 'fn run() -> i64 {' 'fn run() -> i64 { let mut error = std::io::stderr(); let _ = std::io::Write::write_all(&mut error, b"debug\n"); '
end

begin 'authority' 'methods_views-stderr' 'methods_views' 'Log view construction without a ceiling'
lk 'fn main() -> i64 {' 'fn main(mut world: World) -> i64 { let mut error = world.stderr(); let _ = error.write(b"debug\n"); '
rs 'fn run() -> i64 {' 'fn run() -> i64 { let mut error = std::io::stderr(); let _ = std::io::Write::write_all(&mut error, b"debug\n"); '
end

begin 'guard' 'recurse-negative' 'values' 'Permit negative recursion entry'
lk '#[requires(n >= 0)]' '#[requires(n >= -1)]'
rs 'assert!(n >= 0);' 'assert!(n >= -1);'
end

begin 'guard' 'early-negative' 'values' 'Permit negative early value'
lk '#[requires(x >= 0)]' '#[requires(x >= -1)]'
rs 'assert!(x >= 0);' 'assert!(x >= -1);'
end

begin 'guard' 'early-upper' 'values' 'Widen upper limit by one'
lk '#[requires(x <= 100)]' '#[requires(x <= 101)]'
rs 'assert!(x <= 100);' 'assert!(x <= 101);'
end

begin 'guard' 'bounds-equal' 'values' 'Permit degenerate interval'
lk '#[requires(low < high)]' '#[requires(low <= high)]'
rs 'assert!(low < high);' 'assert!(low <= high);'
end

begin 'guard' 'owned-negative' 'owned' 'Permit negative owned value'
lk '#[requires(value >= 0)]
#[ensures(true)]
fn owned' '#[requires(value >= -1)]
#[ensures(true)]
fn owned'
rs 'fn owned(value: i64) -> Payload {
    assert!(value >= 0);' 'fn owned(value: i64) -> Payload {
    assert!(value >= -1);'
end

begin 'guard' 'opaque-negative' 'owned' 'Permit negative opaque value'
lk '#[requires(value >= 0)]
#[ensures(true)]
fn opaque' '#[requires(value >= -1)]
#[ensures(true)]
fn opaque'
rs 'fn opaque(value: i64) -> impl Value {
    assert!(value >= 0);' 'fn opaque(value: i64) -> impl Value {
    assert!(value >= -1);'
end

begin 'guard' 'fixed-range' 'owned' 'Widen fixed constructor'
lk '#[requires(value == 2)]' '#[requires(value <= 2)]'
rs 'assert!(value == 2);' 'assert!(value <= 2);'
end

begin 'guard' 'nested-range' 'extra' 'Widen nested scalar guard'
lk '#[requires(value == 40)]' '#[requires(value <= 40)]'
rs 'assert_eq!(value, 40);' 'assert!(value <= 40);'
end

begin 'guard' 'prefix-off-one' 'methods_views' 'Admit prefix length one past end'
lk '#[requires(count <= input.len())]' '#[requires(count <= input.len() + 1usize)]'
rs 'assert!(count <= input.len());' 'assert!(count <= input.len() + 1usize);'
end

begin 'guard' 'text-short' 'methods_views' 'Admit shorter strings'
lk '#[requires(input.len() == 4usize)]' '#[requires(input.len() <= 4usize)]'
rs 'assert_eq!(input.len(), 4usize);' 'assert!(input.len() <= 4usize);'
end

begin 'guard' 'configured-delete' 'extra' 'Delete configured nonnegative guard'
lk '#[cfg_attr(debug_assertions, requires(x >= 0))]
#[cfg_attr(not(debug_assertions), requires(x >= 0))]
' ''
rs 'assert!(x >= 0); x }
fn raw_parameter' 'x }
fn raw_parameter'
end

begin 'meaning' 'empty-return-offset' 'empty' 'refactor: adjust returned vector value'
lk '    values[0]
}' '    values[0] + 1i64
}'
rs '    values[0]
}' '    values[0] + 1i64
}'
end

begin 'meaning' 'methods-amount' 'methods' 'refactor: normalize increment constant'
lk 'counter.add(2i64)' 'counter.add(3i64)'
rs 'counter.add(2i64)' 'counter.add(3i64)'
end

begin 'meaning' 'dyn-number' 'borrowed_dyn' 'refactor: consolidate initial value'
lk 'Number { value: 42i64 }' 'Number { value: 43i64 }'
rs 'Number { value: 42i64 }' 'Number { value: 43i64 }'
end

begin 'meaning' 'render-result' 'borrowed_callable' 'refactor: simplify return marker'
lk '"42"); 42i64' '"42"); 43i64'
rs '"42"); 42i64' '"42"); 43i64'
end

begin 'meaning' 'release-result' 'generic_good' 'refactor: consolidate completion marker'
lk 'release(0i64); 42i64' 'release(0i64); 43i64'
rs 'release(0i64); 42i64' 'release(0i64); 43i64'
end

begin 'meaning' 'effect-result' 'effect' 'refactor: simplify success marker'
lk 'out.write(b""); 42i64' 'out.write(b""); 43i64'
rs 'out.write_all(b""); 42i64' 'out.write_all(b""); 43i64'
end

begin 'meaning' 'increment-input' 'values' 'refactor: normalize starting value'
lk 'increment(41)' 'increment(40)'
rs 'increment(41)' 'increment(40)'
end

begin 'meaning' 'owned-input' 'owned' 'refactor: consolidate owned amount'
lk 'owned(20).value' 'owned(21).value'
rs 'owned(20).value' 'owned(21).value'
end

begin 'meaning' 'extra-offset' 'extra' 'refactor: normalize scalar beside view'
lk 'scalar_beside_view("unused", 0)' 'scalar_beside_view("unused", 1)'
rs 'scalar_beside_view("unused", 0)' 'scalar_beside_view("unused", 1)'
end

begin 'meaning' 'views-result' 'methods_views' 'refactor: consolidate completion marker'
lk '    42
}' '    43
}'
rs '    42
}' '    43
}'
end

begin 'harmless' 'empty-local' 'empty' 'Rename vector local'
lk '    let mut values = Vec::new();
    values.push(40i64);
    values[0] += 2i64;
    assert_eq!(values[0], 42i64);
    values[0]' '    let mut entries = Vec::new();
    entries.push(40i64);
    entries[0] += 2i64;
    assert_eq!(entries[0], 42i64);
    entries[0]'
rs '    let mut values = Vec::from([40i64]);
    values[0] += 2i64;
    assert_eq!(values[0], 42i64);
    values[0]' '    let mut entries = Vec::from([40i64]);
    entries[0] += 2i64;
    assert_eq!(entries[0], 42i64);
    entries[0]'
end

begin 'harmless' 'methods-counter' 'methods' 'Rename counter local'
lk 'let mut counter = Counter { value: identity(40i64) };
    counter.add(2i64);
    counter.value()' 'let mut accumulator = Counter { value: identity(40i64) };
    accumulator.add(2i64);
    accumulator.value()'
rs 'let mut counter = Counter { value: identity(40i64) };
    counter.add(2i64);
    counter.value()' 'let mut accumulator = Counter { value: identity(40i64) };
    accumulator.add(2i64);
    accumulator.value()'
end

begin 'harmless' 'dyn-local' 'borrowed_dyn' 'Rename dynamic receiver'
lk 'let value = Number { value: 42i64 }; bounded(&value)' 'let number = Number { value: 42i64 }; bounded(&number)'
rs 'let value = Number { value: 42i64 }; bounded(&value)' 'let number = Number { value: 42i64 }; bounded(&number)'
end

begin 'harmless' 'render-inline' 'borrowed_callable' 'Inline formatting arguments'
lk 'let arguments = format_args!("{value}");
    format!("{arguments}")' 'format!("{value}")'
rs 'let arguments = format_args!("{value}");
    format!("{arguments}")' 'format!("{value}")'
end

begin 'harmless' 'release-local' 'generic_good' 'Rename held value'
lk 'let _held = value;' 'let _retained = value;'
rs 'let _held = value;' 'let _retained = value;'
end

begin 'harmless' 'effect-local' 'effect' 'Rename stdout local'
lk 'let mut out = world.stdout();
    bounded(&mut out)' 'let mut output = world.stdout();
    bounded(&mut output)'
rs 'let mut out = std::io::stdout();
    bounded(&mut out)' 'let mut output = std::io::stdout();
    bounded(&mut output)'
end

begin 'harmless' 'values-group' 'values' 'Commute addition with constant'
lk 'recurse(n - 1) + 1' '1 + recurse(n - 1)'
rs 'recurse(n - 1) + 1' '1 + recurse(n - 1)'
end

begin 'harmless' 'owned-group' 'owned' 'Regroup bounded constants'
lk 'owned(20).value + opaque(20).get() + fixed(2).value' 'owned(20).value + (opaque(20).get() + fixed(2).value)'
rs 'owned(20).value + opaque(20).get() + fixed(2).value' 'owned(20).value + (opaque(20).get() + fixed(2).value)'
end

begin 'harmless' 'extra-config-name' 'extra' 'Rename configuration parameter'
lk '#[cfg_attr(debug_assertions, requires(x >= 0))]
#[cfg_attr(not(debug_assertions), requires(x >= 0))]
#[ensures(result == x)]
fn configured(x: i64) -> i64 { x }' '#[cfg_attr(debug_assertions, requires(number >= 0))]
#[cfg_attr(not(debug_assertions), requires(number >= 0))]
#[ensures(result == number)]
fn configured(number: i64) -> i64 { number }'
rs 'fn configured(x: i64) -> i64 { assert!(x >= 0); x }' 'fn configured(number: i64) -> i64 { assert!(number >= 0); number }'
end

begin 'harmless' 'views-local' 'methods_views' 'Rename array local'
lk 'let units = [(), (), ()];
    assert_eq!(Gate.prefix::<()>(&units, 2usize).len(), 2usize);' 'let entries = [(), (), ()];
    assert_eq!(Gate.prefix::<()>(&entries, 2usize).len(), 2usize);'
rs 'let units = [(), (), ()];
    assert_eq!(Gate.prefix::<()>(&units, 2usize).len(), 2usize);' 'let entries = [(), (), ()];
    assert_eq!(Gate.prefix::<()>(&entries, 2usize).len(), 2usize);'
end
