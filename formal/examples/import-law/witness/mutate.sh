#!/usr/bin/env bash
# Prepare a compiler with four independently selected replay defects.
set -euo pipefail

if [[ $# != 1 || ! -d $1 ]]; then
    printf 'usage: %s EXTRACTED-TREE\n' "$0" >&2
    exit 2
fi
cd -- "$1"
if [[ -e .git || ! -f AGENTS.md ]]; then
    printf 'expected an extracted source tree without Git metadata\n' >&2
    exit 2
fi

replace_once() {
    local path=$1 anchor=$2 replacement=$3 changed
    changed=$(mktemp "$path.XXXXXX")
    if ! awk -v anchor="$anchor" -v replacement="$replacement" '
        {
            start = index($0, anchor)
            if (start) {
                matches++
                rest = substr($0, start + length(anchor))
                if (index(rest, anchor)) matches++
                $0 = substr($0, 1, start - 1) replacement rest
            }
            print
        }
        END { if (matches != 1) exit 1 }
    ' "$path" > "$changed"; then
        rm -- "$changed"
        printf 'expected one anchor in %s: %s\n' "$path" "$anchor" >&2
        exit 1
    fi
    cat "$changed" > "$path"
    rm -- "$changed"
}

law=src/check/driver/units/law.vva
model=src/check/driver/units/law/model.vva
transition=src/check/driver/units/law/transition.vva
harness=tools/witness-law-test.sh

cat >> "$law" <<'MUTANT'

fn selected_mutant(program: &ir::Program, marker: &str) -> bool {
    for source in &program.sources {
        if source.contains(marker) { return true; }
    }
    false
}
MUTANT

replace_once "$model" \
    'unit_id != 0usize || !entry_imports.contains(&*function)' \
    'unit_id != 0usize || (!entry_imports.contains(&*function) && !super::selected_mutant(&program, "witness-law-misbinding."))'
replace_once "$model" 'let provider = selected(store, records, &binding.unit)?;' \
    'let mut provider = selected(store, records, &binding.unit)?;
                    if binding.unit == "witness" && super::selected_mutant(&program, "witness-law-stale.") {
                        let cache = "experiment-replay-stale";
                        let identity = &binding.interface_identity;
                        if let Some(bytes) = store.get(cache, identity) {
                            provider.program = crate::ir_binary::read(&bytes).unwrap();
                        } else {
                            store.put(cache, identity, &crate::ir_binary::write(&provider.program));
                        }
                    }'
replace_once "$transition" \
    'model && !exclusive && variants.iter().all(|variant| variant.fields.is_empty())' \
    'model && !exclusive && (variants.iter().all(|variant| variant.fields.is_empty()) ||
            super::selected_mutant(program, "witness-law-payload."))'
replace_once "$transition" 'if !supported {' \
    'if !supported && !(f.name == "witness::index" && super::selected_mutant(program, "witness-law-shallow.")) {'
replace_once "$harness" 'witness-law.XXXXXX' 'witness-law-${VELVALIA_WITNESS_MUTANT}.XXXXXX'
