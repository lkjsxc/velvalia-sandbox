#!/usr/bin/env bash
# Check the optional Rust mirror before building the witness crate.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Run the actual Cargo adapter with its own clean OUT_DIR.
rustc --edition=2024 witness/build.rs -o "$work/stage"
CARGO_MANIFEST_DIR="$PWD/witness" OUT_DIR="$work" "$work/stage" >/dev/null
driver="$work/source/src/check/driver"

# structure.rs is itself loaded via #[path]. A bare mod looks one level too high.
check_child() {
    local dir=$1
    if ! awk '
        /^[[:space:]]*mod[[:space:]]+join_evidence[[:space:]]*;[[:space:]]*$/ {
            declarations++
            if (previous == "#[path = \"structure/join_evidence.rs\"]") bound++
        }
        { previous = $0 }
        END { exit !(declarations == 1 && bound == 1) }
    ' "$dir/structure.rs"; then
        echo 'structure.rs: expected one mod join_evidence with #[path = "structure/join_evidence.rs"]' >&2
        return 1
    fi
    if [[ ! -f "$dir/structure/join_evidence.rs" ]]; then
        echo 'structure.rs: missing staged structure/join_evidence.rs' >&2
        return 1
    fi
}

check_child "$driver"
cmp src/check/driver/structure/join_evidence.vva "$driver/structure/join_evidence.vva"

# Mutate only the private output. Neither a bare declaration with trailing
# whitespace nor a stray sibling can stand in for the nested binding.
fixture="$work/fixture"
mkdir -p "$fixture/structure"
cp "$driver/structure.rs" "$fixture/"
cp "$driver/structure/join_evidence.rs" "$fixture/"
if check_child "$fixture" 2>"$work/error"; then
    echo 'accepted missing nested child' >&2
    exit 1
fi
grep -Fxq 'structure.rs: missing staged structure/join_evidence.rs' "$work/error"
mv "$fixture/join_evidence.rs" "$fixture/structure/"
printf 'mod join_evidence; \n' >"$fixture/structure.rs"
if check_child "$fixture" 2>"$work/error"; then
    echo 'accepted unbound mod join_evidence with trailing space' >&2
    exit 1
fi
grep -Fq 'expected one mod join_evidence' "$work/error"
echo 'ok witness staging (structure/join_evidence.rs and two negative controls)'
