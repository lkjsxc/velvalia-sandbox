#!/usr/bin/env bash
# Standalone, non-admitting controls for the Phase A judgments.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
fixture=tests/fixtures/package-rule/structural
mkdir -p target
work=$(mktemp -d "$PWD/target/ord-structural.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
sh tools/harness-closure.sh
"$compiler" ir "$fixture/whole.vva" --library-dir library --inline-limit 0 --no-store -o "$work/whole.vvair"
"$compiler" build src/package_rule_main.vva --library-dir library --runtime-source library/runtime.vva \
    --no-store -o "$work/controls"
"$work/controls" ord-structural "$work" | tee "$work/controls.log"
for n in {1..11}; do grep -q "^ok A$n " "$work/controls.log"; done

# Independent fixed vector for the non-generic selected_compare over i64.
python3 - "$work/controls.log" <<'PY'
from hashlib import sha256
from pathlib import Path
from struct import pack
import sys

def word(value):
    return pack("<Q", value)

def text(name):
    return word(len(name)) + name

def digest(domain, content):
    return sha256(domain + bytes(1) + content).digest()

subject = word(3) + word(64) + word(1)
ordering = word(4) + text(b"$std") + text(b"cmp::Ordering") + 2 * word(0)
signature = digest(b"velvalia-law-signature-1", word(2) + 2 * (word(1) + subject) + ordering)
model = digest(b"velvalia-order-model-1", 2 * word(1) + subject + 2 * word(1) + word(0))
comparator = text(b"fixture") + text(b"selected_compare") + 2 * word(0)
key = 2 * word(1) + text(b"fixture") + subject + comparator
head = key + signature + ordering + 2 * word(1) + model + 6 * word(1) + model + word(0)
trust = word(2) + 2 * word(1) + bytes([7]) * 32 + word(2) + word(1) + bytes([2]) * 32
empty = digest(b"velvalia-law-fact-1", head + word(0)).hex()
changed = digest(b"velvalia-law-fact-1", head + trust).hex()
expected = f"ok A10 data only empty={empty} residual={changed}"
if expected not in Path(sys.argv[1]).read_text().splitlines():
    raise SystemExit("incorrect canonical law statement or trust commitment")
PY

# The typed verification program is local to the generic verifier. Observe
# the drafts at that boundary in a throwaway compiler without changing its
# public interface or providing a production hook. An explicit stop after
# the last check proves the probe ran before any package could be admitted.
mkdir -p "$work/probe/src" "$work/store"
sh tools/harness-closure.sh src/main.vva "$work/probe/src"
cp -R library "$work/probe/"
cp "$work/whole.vvair" "$work/probe/"
python3 - "$work/probe/src/elaborate/packages.vva" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text()
site = 'if let Some((template, _, _)) = extract(compiler, program, *function, prefix) {'
if source.count(site) != 1:
    raise SystemExit("producer observation point changed")
observer = """
            if template.operation.ends_with("::choose") {
                crate::check::units::Package::inspect_law_draft(&template, &draft).unwrap();
                let role = draft.roles.helper.unwrap();
                let binding = &draft.bindings[0usize];
                let map = &actual.total_function_substitution;
                assert_eq!(map.len(), template.program.functions.len());
                assert_eq!(map[draft.roles.operation], *function);
                assert_eq!(actual.requirement_bindings.len(), 1usize);
                let selected = &actual.requirement_bindings[0usize];
                assert_eq!(selected.requirement_id, binding.requirement_id);
                assert_eq!(selected.selected_function, map[binding.abstract_callable]);
                let mut calls = Vec::new();
                for (at, row) in program.functions[map[role]].body.iter().enumerate() {
                    if let ir::Op::Call { function: target, .. } = row.op {
                        assert_eq!(target, selected.selected_function);
                        calls.push((role, at));
                    }
                }
                assert_eq!(calls.len(), 2usize);
                assert!(binding.uses == calls);
                assert_eq!(helper(&program.functions[*function]), Some(map[role]));
                let mut missing = draft.clone();
                missing.bindings[0usize].uses.pop();
                assert_eq!(crate::check::units::Package::inspect_law_draft(&template, &missing).unwrap_err(),
                    "Binding");

                // Recover the same declaration from the resolved origin in
                // the plain program. Capture ALL concrete calls before the
                // legacy specializer replaces the Copy transfer schedule.
                let mut p = crate::ir_text::read(include_str!("../../whole.vvair")).unwrap();
                let mut name = crate::names::with_origin("owner::choose", &template.operation);
                name.push_str("$f");
                let op = p.functions.iter().position(|f: &ir::Function| f.name.starts_with(&name)).unwrap();
                let callee = helper(&p.functions[op]).unwrap();
                let comparison = helper(&p.functions[callee]).unwrap();
                let mut sites = Vec::new();
                for (at, row) in p.functions[callee].body.iter().enumerate() {
                    if let ir::Op::Call { function: target, .. } = row.op {
                        assert_eq!(target, comparison);
                        sites.push((role, at));
                    }
                }
                assert!(sites == binding.uses);
                let mut applied = actual.clone();
                applied.total_function_substitution[draft.roles.operation] = op;
                applied.total_function_substitution[role] = callee;
                applied.total_function_substitution[binding.abstract_callable] = comparison;
                applied.requirement_bindings[0usize].selected_function = comparison;

                // Convert the fixture's owner path and operation label from
                // plain to unit coordinates for the ordinary specializer.
                let file = p.functions[op].file;
                assert!(p.sources[file].ends_with("/owner.vva"));
                assert_eq!(file, p.functions[callee].file);
                p.sources[file] = crate::units::virtual_root("owner");
                p.functions[op].name = template.operation.clone();
                let local = vec![template.clone()];
                let imports: Vec<crate::check::units::Import> = Vec::new();
                let instances = crate::units::packages::instances("owner", &mut p, &local, &imports)
                    .unwrap_or_else(|e| panic!("specialization failed {e}"));
                assert_eq!(instances.len(), 1usize);
                let instance = &instances[0usize];
                crate::check::units::Package::inspect_law_instance(&template, &draft, &p, instance, &applied)
                    .unwrap_or_else(|e| panic!("instance rejected {e}"));
                let mut other = p.functions[comparison].clone();
                other.name = "another_comparison".to_string();
                let target = p.functions.len();
                p.functions.push(other);
                if let ir::Op::Call { function, .. } = &mut p.functions[callee].body[sites[1usize].1].op {
                    *function = target;
                }
                assert_eq!(crate::check::units::Package::inspect_law_instance(
                    &template, &draft, &p, instance, &applied).unwrap_err(), "Binding");
                panic!("ORD_DRAFT_TWO_SITES_OBSERVED");
            }
"""
path.write_text(source.replace(site, site.replace("template, _, _", "template, draft, actual") + observer))
PY
"$compiler" build src/main.vva --source-dir "$work/probe" --library-dir library \
    --runtime-source library/runtime.vva --no-store --inline-limit 0 -o "$work/observer"
umask 077
head -c 32 /dev/urandom >"$work/key"
if "$work/observer" check-units units.vva --source-dir "$fixture" --library-dir library \
    --store "$work/store" --store-key "$work/key" >"$work/probe.log" 2>&1; then
    echo "producer probe was not reached" >&2
    exit 1
fi
grep -Fq 'ORD_DRAFT_TWO_SITES_OBSERVED' "$work/probe.log" || { cat "$work/probe.log" >&2; exit 1; }
echo 'ok source draft and concrete instance checked both resolved comparison sites before admission'
