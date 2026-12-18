#!/usr/bin/env bash
set -euo pipefail
id=$1
tree=$2
seed=$3
cd "$tree"
# The test root retains the exact historical module graph. Only the test entry
# is new; the historical compiler sources and source API remain unchanged.
sed '/^pub fn main(mut world:/,$d; /^pub fn main(world:/,$d' src/main.vva > src/behavior_probe.vva
case "$id" in
11)
    cat >> src/behavior_probe.vva <<'SOURCE'
pub fn main(mut world: World) {
    assert!(resolve::intrinsic_name("bool"));
    assert!(resolve::intrinsic_name("u8"));
    assert!(resolve::intrinsic_name("u16"));
    assert!(resolve::intrinsic_name("u32"));
    assert!(resolve::intrinsic_name("u64"));
    assert!(resolve::intrinsic_name("usize"));
    assert!(resolve::intrinsic_name("i8"));
    assert!(resolve::intrinsic_name("i16"));
    assert!(resolve::intrinsic_name("i32"));
    assert!(resolve::intrinsic_name("i64"));
    assert!(resolve::intrinsic_name("isize"));
    assert!(resolve::intrinsic_name("f64"));
    assert!(resolve::intrinsic_name("str"));
    assert!(resolve::intrinsic_name("char"));
    assert!(resolve::intrinsic_name("Vec"));
    assert!(resolve::intrinsic_name("Box"));
    assert!(resolve::intrinsic_name("World"));
    assert!(resolve::intrinsic_name("Arguments"));
    assert!(resolve::intrinsic_name("Environment"));
    assert!(resolve::intrinsic_name("ExitStatus"));
    assert!(resolve::intrinsic_name("Stdout"));
    assert!(resolve::intrinsic_name("Stdin"));
    assert!(resolve::intrinsic_name("Stderr"));
    assert!(resolve::intrinsic_name("Directory"));
    assert!(resolve::intrinsic_name("ReadDirectory"));
    assert!(resolve::intrinsic_name("ReadFile"));
    assert!(resolve::intrinsic_name("ForeignCommand"));
    assert!(resolve::intrinsic_name("NullDevice"));
    assert!(resolve::intrinsic_name("File"));
    assert!(resolve::intrinsic_name("Process"));
    assert!(resolve::intrinsic_name("Clock"));
    assert!(resolve::intrinsic_name("Child"));
    assert!(resolve::intrinsic_name("Listener"));
    assert!(resolve::intrinsic_name("Connector"));
    assert!(resolve::intrinsic_name("Readiness"));
    assert!(resolve::intrinsic_name("Entropy"));
    assert!(resolve::intrinsic_name("Stop"));
    assert!(resolve::intrinsic_name("Copy"));
    assert!(resolve::intrinsic_name("Clone"));
    assert!(resolve::intrinsic_name("Ord"));
    assert!(resolve::intrinsic_name("Eq"));
    assert!(resolve::intrinsic_name("PartialEq"));
    assert!(resolve::intrinsic_name("PartialOrd"));
    assert!(resolve::intrinsic_name("Send"));
    assert!(resolve::intrinsic_name("Sync"));
    assert!(resolve::intrinsic_name("Data"));
    assert!(resolve::intrinsic_name("Drop"));
    assert!(resolve::intrinsic_name("Fn"));
    assert!(resolve::intrinsic_name("FnMut"));
    assert!(resolve::intrinsic_name("FnOnce"));
    assert!(!resolve::intrinsic_name("Unknown"));
    assert!(!resolve::intrinsic_name("String"));
    assert!(!resolve::intrinsic_name("u128"));
    assert!(!resolve::intrinsic_name("copy"));
    assert!(!resolve::intrinsic_name("ForeignSessions"));
    assert!(elaborate::semantic::intrinsic_method_name("wrapping_add"));
    assert!(elaborate::semantic::intrinsic_method_name("to_bits"));
    assert!(elaborate::semantic::intrinsic_method_name("len_utf8"));
    assert!(elaborate::semantic::intrinsic_method_name("starts_with"));
    assert!(elaborate::semantic::intrinsic_method_name("as_mut_slice"));
    assert!(elaborate::semantic::intrinsic_method_name("push"));
    assert!(elaborate::semantic::intrinsic_method_name("stdout"));
    assert!(elaborate::semantic::intrinsic_method_name("fill"));
    assert!(elaborate::semantic::intrinsic_method_name("requested"));
    assert!(elaborate::semantic::intrinsic_method_name("clone_from"));
    assert!(elaborate::semantic::intrinsic_method_name("ne"));
    assert!(elaborate::semantic::intrinsic_method_name("ge"));
    assert!(!elaborate::semantic::intrinsic_method_name("unknown_method"));
    assert!(!elaborate::semantic::intrinsic_method_name("Clone"));
    assert!(!elaborate::semantic::intrinsic_method_name("push_back"));
    assert!(!elaborate::semantic::intrinsic_method_name("$order"));
    world.stdout().write(b"behavior probe passed\n");
}
SOURCE
    ;;
20)
    cat >> src/behavior_probe.vva <<'SOURCE'
pub fn main(mut world: World) {
    let text = "// café\nfn callee(value: i64) -> i64 { value + 1i64 }\nfn main() -> i64 { callee(41i64) }";
    let parsed = syntax::parse(text).unwrap_or_else(|_| panic!("parse"));
    let resolved = resolve::resolve(&parsed).unwrap_or_else(|_| panic!("resolve"));
    let raw = elaborate::elaborate_resolved(&resolved).unwrap_or_else(|_| panic!("elaborate"));
    let checked = check::check(raw).unwrap_or_else(|_| panic!("check"));
    let inputs = vec![(resolved.files[0usize].path.clone(), text.as_bytes().to_vec())];
    let full = semantic::catalog(&resolved, &inputs, &checked).unwrap();
    let declarations = semantic::catalog_items(&resolved, &inputs, &checked).unwrap();
    assert!(full.references_recorded);
    assert!(!declarations.references_recorded);
    assert!(!full.references.is_empty());
    assert!(declarations.references.is_empty());
    assert!(declarations.unresolved.is_empty());
    assert!(full.items.iter().any(|item| item.kind == "call-site"));
    assert!(!declarations.items.iter().any(|item| item.kind == "call-site"));
    assert!(declarations.by_identity.contains_key(&"callee".to_string()));
    assert!(declarations.by_identity.contains_key(&"callee::param:value".to_string()));
    assert!(declarations.by_identity.contains_key(&"main".to_string()));
    assert_eq!(full.input_digest, declarations.input_digest);
    for item in &declarations.items {
        let other = &full.items[*full.by_identity.get(&item.identity).unwrap()];
        assert_eq!(item.text, other.text);
        assert_eq!(item.signature, other.signature);
        assert_eq!(item.start, other.start);
        assert_eq!(item.end, other.end);
    }
    world.stdout().write(b"behavior probe passed\n");
}
SOURCE
    ;;
*) exit 2;;
esac
# Missing expected API is a behavioral refusal, not a successful build.
if ! "$seed" build src/behavior_probe.vva --library-dir library --runtime-source library/runtime.vva -o behavior-probe --no-store > api-build.log 2>&1; then
    cat api-build.log >&2
    if [[ $id == 11 ]] && grep -Eq 'intrinsic_(name|method_name)' api-build.log; then exit 1; fi
    if [[ $id == 20 ]] && grep -Eq 'catalog_items|references_recorded' api-build.log; then exit 1; fi
    exit 2
fi
# Successful execution must explicitly publish the sentinel after all assertions.
set +e
./behavior-probe > api-result.log 2>&1
status=$?
set -e
cat api-result.log
echo "probe exit=$status"
test "$status" = 0
grep -Fxq 'behavior probe passed' api-result.log
