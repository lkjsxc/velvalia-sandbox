#!/usr/bin/env bash
# Exact import facts cannot authorize a refused source root.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# -le 3 ]] || { printf 'usage: %s [compiler [rustc [baseline-compiler]]]\n' "$0" >&2; exit 2; }
compiler=$(realpath "${1:-target/velvalia}")
witness=${2:-}
baseline=${3:-}
if [[ -n $witness ]]; then witness=$(command -v "$witness"); fi
if [[ -n $baseline ]]; then baseline=$(realpath "$baseline"); fi
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/partial-import.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for name in error verifier-error rust-error; do
            if [[ -s $work/$name ]]; then tail -n 35 "$work/$name" >&2; fi
        done
    fi
    if [[ ${VELVALIA_PARTIAL_KEEP:-0} == 1 ]]; then printf 'retained_import_fixture=%s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'partial-import: %s\n' "$*" >&2; exit 1; }
cases=(import_replay import_ambiguity import_poison import_nonleak import_outer_local import_macro_local import_empty import_pattern import_pattern_hidden import_namespaces import_ambiguous_inner import_ambiguous_outer import_ambiguous_pattern import_explicit_patterns import_grouped import_block_hidden import_inner_ambiguity import_inner_poison import_type_local import_enum_glob import_macro_reexport)
valids=(replay ambiguity poison nonleak pattern pattern-hidden namespaces ambiguous-inner ambiguous-outer explicit-patterns grouped block-hidden outer-local macro-local inner-ambiguity inner-poison type-local block-projected pattern-projected enum-glob macro-reexport)
mkdir "$work/cases"
for name in "${cases[@]}"; do cp "tests/fixtures/partial_check/$name.vva" "$work/cases/"; done
verifier_compiler=${baseline:-$compiler}
"$verifier_compiler" build tests/fixtures/partial_import_verify.vva --library-dir "$library" --no-store -o "$work/verify" > "$work/verifier-output" 2> "$work/verifier-error" || fail 'verifier build'
sed '/^fn refusal()/d' "$work/cases/import_macro_reexport.vva" > "$work/macro-reexport-valid.vva"
sed '/^fn refusal()/d' "$work/cases/import_replay.vva" > "$work/replay-valid.vva"
sed '/^fn refusal()/d' "$work/cases/import_pattern.vva" > "$work/pattern-valid.vva"
sed '/^fn refusal()/d' "$work/cases/import_namespaces.vva" > "$work/namespaces-valid.vva"
sed '/^fn refusal()/d' "$work/cases/import_pattern_hidden.vva" > "$work/pattern-hidden-valid.vva"
sed '/^    fn x()/d' "$work/pattern-hidden-valid.vva" > "$work/pattern-projected-valid.vva"
sed '/^mod conflict {$/,/^}$/d; /^fn local_conflict()/,/^}$/d; /^fn refusal()/d' \
    "$work/cases/import_ambiguity.vva" > "$work/ambiguity-valid.vva"
sed '/^fn after()/,/^}$/d; /^fn sibling()/,/^}$/d; /^fn other()/d; /^fn refusal()/d' \
    "$work/cases/import_nonleak.vva" > "$work/nonleak-valid.vva"
sed 's/\*mut Absent/i64/; /^fn probe()/d' "$work/cases/import_poison.vva" > "$work/poison-valid.vva"
cat >> "$work/poison-valid.vva" <<'EOF'
mod absent { pub const thing: i64 = 0; }
fn probe() -> i64 {
    if local_bad() == 42 && local_glob() == 4 && missing_glob() == 42
        && missing_explicit() == 42 && contaminated::blocked() == 4
        && unrelated() == 42 { 42 } else { 0 }
}
EOF
for name in ambiguity poison nonleak; do
    sed '/^fn refusal()/d' "$work/cases/import_$name.vva" > "$work/$name-invalid.vva"
done
cp "$work/poison-invalid.vva" "$work/poison-type-invalid.vva"
printf '\nmod absent { pub const thing: i64 = 0; }\n' >> "$work/poison-type-invalid.vva"
for name in ambiguous_inner ambiguous_outer ambiguous_pattern explicit_patterns grouped block_hidden; do
    sed '/^fn refusal()/d' "$work/cases/import_$name.vva" > "$work/${name//_/-}-valid.vva"
done
sed '/^    fn x()/d' "$work/block-hidden-valid.vva" > "$work/block-projected-valid.vva"
for name in outer_local macro_local type_local enum_glob; do
    sed '/^fn refusal()/d' "$work/cases/import_$name.vva" > "$work/${name//_/-}-valid.vva"
done
sed '/^fn ambiguous()/,/^}/d; /^fn refusal()/d' "$work/cases/import_inner_ambiguity.vva" > "$work/inner-ambiguity-valid.vva"
sed '/^fn refusal()/d' "$work/cases/import_inner_ambiguity.vva" > "$work/inner-ambiguity-invalid.vva"
sed 's/\*mut Absent/i64/; /^fn probe()/d' "$work/cases/import_inner_poison.vva" > "$work/inner-poison-valid.vva"
cat >> "$work/inner-poison-valid.vva" <<'EOF'
fn probe() -> i64 { if explicit() == 1 && glob() == 1 { 42 } else { 0 } }
EOF
cp "$work/cases/import_inner_poison.vva" "$work/inner-poison-invalid.vva"
mkdir "$work/edit"
head -c 32 /dev/urandom > "$work/edit-key"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"probe","source":"{ 0i64 }"}]}' > "$work/edit-request"
checks=0
boundary_values=0
refusals=0
for mode in off on; do
    # Explicit binding modes in ambiguous globs are shared positive controls.
    # The bare twin must remain blocked in the diagnostic report. Ordinary
    # velvalia still admits that isolated root, unlike Rust; count those
    # routes as a frontend boundary. The changed block projection now agrees
    # with Rust because its newly visible inner import hides the outer local.
    # The changed pattern projection also agrees with Rust: the glob-visible
    # scalar constant makes the macro's bare `x` a constant pattern (value 0).
    for name in "${valids[@]}" ambiguous-pattern; do
        source="$work/$name-valid.vva"
        expected=42
        if [[ $name == block-projected ]]; then expected=22; fi
        if [[ $name == pattern-projected ]]; then expected=0; fi
        "$compiler" ir "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" --no-store -o "$work/$name-$mode.vvair" > "$work/output" 2> "$work/error" || fail "$name valid $mode IR"
        for engine in native interpreter; do
            actual=$("$compiler" run "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" --engine "$engine" --no-store 2> "$work/error") || fail "$name valid $mode/$engine"
            [[ $actual == "$expected" ]] || fail "$name valid $mode/$engine value"
            actual=$("$compiler" run "$work/$name-$mode.vvair" --entry probe --engine "$engine" --no-store 2> "$work/error") || fail "$name IR $mode/$engine"
            [[ $actual == "$expected" ]] || fail "$name IR $mode/$engine value"
            case "$name" in
                ambiguous-pattern) boundary_values=$((boundary_values + 2)) ;;
                *) checks=$((checks + 2)) ;;
            esac
        done
        # These cases exercise the corrected meaning rather than preserving
        # the baseline's inherited-local precedence or macro marked spelling.
        if [[ -n $baseline && $name != outer-local && $name != macro-local
            && $name != inner-poison && $name != block-projected
            && $name != pattern-projected && $name != macro-reexport ]]; then
            "$baseline" ir "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" --no-store -o "$work/baseline.vvair" > "$work/output" 2> "$work/error" || fail "$name baseline valid IR"
            cmp "$work/baseline.vvair" "$work/$name-$mode.vvair" || fail "$name $mode ordinary IR changed"
        fi
    done
    for name in "${cases[@]}"; do
        source="$work/cases/$name.vva"
        status=0
        "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store --stats > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$name $mode retained source refusal"
        "$work/verify" "$source" "$name" < "$work/error" > "$work/verified" 2> "$work/verifier-error" || fail "$name $mode exact item report"
        cat "$work/verified"
        case "$name" in
            import_ambiguous_inner|import_ambiguous_outer|import_ambiguous_pattern|import_explicit_patterns|import_block_hidden)
                ! grep -q ': E_NAME ' "$work/error" || fail "$name $mode invented a lookup diagnostic"
                ;;
        esac
        if [[ $name == import_replay ]]; then
            sed 's/"status":"checked"/"status":"blocked"/' "$work/error" > "$work/mutated-report"
            if "$work/verify" "$source" "$name" < "$work/mutated-report" > "$work/mutant-output" 2> "$work/mutant-error"; then
                fail 'independent report verifier accepted a changed checked row'
            fi
        fi
        if [[ -n $baseline && $name != import_macro_reexport ]]; then
            status=0
            if [[ $name == import_ambiguous_pattern ]]; then
                # The old partial inspector invented a pattern E_NAME here.
                # Compare the real admission refusal, which remains unchanged.
                "$baseline" build "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" --no-store -o "$work/baseline-refused" > "$work/baseline-output" 2> "$work/baseline-error" || status=$?
            else
                "$baseline" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store > "$work/baseline-output" 2> "$work/baseline-error" || status=$?
            fi
            [[ $status == 1 && ! -s $work/baseline-output ]] || fail "$name $mode baseline refusal"
            while IFS= read -r line; do
                [[ $line == *': E_'* && $line != *': E_BLOCKED '* ]] || continue
                grep -Fxq -- "$line" "$work/error" || fail "$name $mode lost an original diagnostic"
            done < "$work/baseline-error"
        fi
        for engine in native interpreter; do
            status=0
            "$compiler" run "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" --engine "$engine" --no-store > "$work/output" 2> "$work/refused-error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$name $mode/$engine executed a refused root"
            ! grep -q '^VELVALIA_ITEMS ' "$work/refused-error" || fail 'item report entered execution admission'
            refusals=$((refusals + 1))
        done
        for command in build ir; do
            printf 'unreplaced destination\n' > "$work/destination"
            cp "$work/destination" "$work/destination-before"
            status=0
            "$compiler" "$command" "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" --no-store -o "$work/destination" > "$work/output" 2> "$work/refused-error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$name $mode published a refused root"
            cmp "$work/destination-before" "$work/destination" || fail "$name $mode changed refused destination"
            ! grep -q '^VELVALIA_ITEMS ' "$work/refused-error" || fail 'item report entered artifact admission'
            refusals=$((refusals + 1))
        done
        cp "$source" "$work/edit/main.vva"
        for edit_mode in dry-run apply; do
            edit_flags=()
            if [[ $edit_mode == dry-run ]]; then edit_flags=(--dry-run); fi
            status=0
            "$compiler" edit main.vva --source-dir "$work/edit" --library-dir "$library" \
                --debug-assertions "$mode" --no-store --store-key "$work/edit-key" \
                --request "$work/edit-request" "${edit_flags[@]}" > "$work/output" 2> "$work/refused-error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$name $mode edit $edit_mode admitted a refused root"
            code=E_CAPABILITY
            if [[ $name == import_poison || $name == import_inner_poison ]]; then code=E_UNSUPPORTED; fi
            grep -q ": $code " "$work/refused-error" || fail "$name $mode edit lost original refusal"
            cmp "$source" "$work/edit/main.vva" || fail "$name $mode edit changed refused source"
            [[ ! -e $work/edit/.velvalia-edit.pending ]] || fail "$name $mode edit left a pending transaction"
            refusals=$((refusals + 1))
        done
    done
    # Remove the unrelated capability refusal so the ordinary route must reach
    # ambiguity and absent lexical bindings themselves.
    for name in ambiguity nonleak poison inner-ambiguity inner-poison; do
        code=E_NAME
        if [[ $name == poison || $name == inner-poison ]]; then code=E_UNSUPPORTED; fi
        for engine in native interpreter; do
            status=0
            "$compiler" run "$work/$name-invalid.vva" --entry probe --library-dir "$library" --debug-assertions "$mode" --engine "$engine" --no-store > "$work/output" 2> "$work/refused-error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$name ordinary $mode/$engine accepted"
            grep -q "$code" "$work/refused-error" || fail "$name ordinary $mode/$engine wrong refusal"
            refusals=$((refusals + 1))
        done
    done
done
printf 'ok partial-import: both modes, exact slots/dependencies/causes/poison owners, %s source/IR value routes and %s execution/publication/edit/lookup refusals\n' "$checks" "$refusals"
printf 'ok partial-import frontend boundaries: %s source/IR value routes, reported separately from Rust agreement\n' "$boundary_values"
if [[ -n $baseline ]]; then
    printf 'ok partial-import baseline: unchanged accepted twins preserve exact ordinary IR in both modes and every prior ordinary primary diagnostic remains\n'
fi
if [[ -n $witness ]]; then
    rust_values=0
    rust_verdicts=0
    for mode in off on; do
        for level in 0 3; do
            for name in "${valids[@]}"; do
                expected=42
                if [[ $name == block-projected ]]; then expected=22; fi
                if [[ $name == pattern-projected ]]; then expected=0; fi
                cp "$work/$name-valid.vva" "$work/rust.vva"
                printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.vva"
                "$witness" --edition=2021 --crate-name partial_imports -C "debug-assertions=$mode" -C "opt-level=$level" "$work/rust.vva" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error" || fail "Rust $name valid $mode/$level"
                [[ $("$work/rust") == "$expected" ]] || fail "Rust $name valid $mode/$level value"
                rust_values=$((rust_values + 1))
            done
            for name in "${cases[@]}"; do
                cp "$work/cases/$name.vva" "$work/rust.vva"
                printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.vva"
                status=0
                "$witness" --edition=2021 --crate-name partial_imports -C "debug-assertions=$mode" -C "opt-level=$level" "$work/rust.vva" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error" || status=$?
                case "$name" in
                    import_replay|import_outer_local|import_macro_local|import_empty|import_pattern|import_pattern_hidden|import_namespaces|import_ambiguous_inner|import_ambiguous_outer|import_explicit_patterns|import_grouped|import_block_hidden|import_type_local|import_enum_glob|import_macro_reexport)
                        [[ $status == 0 && $("$work/rust") == 42 ]] || fail "Rust capability-boundary $name $mode/$level"
                        ;;
                    import_ambiguity|import_nonleak|import_poison|import_ambiguous_pattern|import_inner_ambiguity|import_inner_poison)
                        [[ $status != 0 ]] || fail "Rust accepted $name $mode/$level"
                        code=E0659
                        if [[ $name == import_nonleak ]]; then code=E0425; fi
                        if [[ $name == import_poison ]]; then code=E0432; fi
                        if [[ $name == import_inner_poison ]]; then code=E0412; fi
                        grep -Fq "error[$code]" "$work/rust-error" || fail "Rust wrong refusal for $name $mode/$level"
                        ;;
                esac
                rust_verdicts=$((rust_verdicts + 1))
            done
            cp "$work/ambiguous-pattern-valid.vva" "$work/rust.vva"
            printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.vva"
            if "$witness" --edition=2021 --crate-name partial_imports -C "debug-assertions=$mode" -C "opt-level=$level" "$work/rust.vva" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error"; then
                fail "Rust accepted isolated bare ambiguous pattern $mode/$level"
            fi
            grep -Fq 'error[E0659]' "$work/rust-error" || fail "Rust isolated bare ambiguous pattern $mode/$level wrong refusal"
            rust_verdicts=$((rust_verdicts + 1))
            cp "$work/poison-type-invalid.vva" "$work/rust.vva"
            printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.vva"
            if "$witness" --edition=2021 --crate-name partial_imports -C "debug-assertions=$mode" -C "opt-level=$level" "$work/rust.vva" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error"; then
                fail "Rust accepted isolated poisoned type $mode/$level"
            fi
            grep -Fq 'error[E0412]' "$work/rust-error" || fail "Rust isolated poison $mode/$level wrong refusal"
            rust_verdicts=$((rust_verdicts + 1))
        done
    done
    printf 'ok partial-import Rust: %s agreed values and %s context/boundary verdicts; opt0/opt3 and both configurations\n' "$rust_values" "$rust_verdicts"
fi
