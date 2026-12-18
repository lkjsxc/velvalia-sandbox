#!/usr/bin/env bash
# Score independent matched edits without executing mutant programs.
set -euo pipefail
cd "$(dirname "$0")/.."
publish=0
unit_mode=0
if [[ ${1:-} == --units ]]; then
    unit_mode=1
    shift
    set -- --publish "$@"
fi
if [[ ${1:-} == --publish ]]; then
    publish=1
    shift
    [[ $# == 2 ]] || { echo "usage: $0 --publish COMPILER SOURCE_REV" >&2; exit 2; }
    rev=$(git rev-parse --verify "$2^{commit}")
    # One compiler for checking, advisory certificates and policy.
    set -- "$1" "$rev" "$1" "$rev"
fi
if (( $# != 2 && $# != 4 )); then
    echo "usage: $0 MAIN_COMPILER MAIN_REV [CERTIFICATE_COMPILER CERTIFICATE_REV]" >&2
    exit 2
fi
compiler=$(realpath "$1")
main_rev=$2
cert=
cert_rev=unavailable
if (( $# == 4 )); then
    cert=$(realpath "$3")
    cert_rev=$4
fi
root=$PWD
library=$root/library
corpus=$root/bench/refusal-yield-corpus
work=$(mktemp -d)
cleanup() {
    local code=$?
    trap - EXIT
    if ((code)); then
        echo "scoring failed; logs retained at $work" >&2
    else
        rm -rf -- "$work"
    fi
    exit "$code"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { echo "$*" >&2; exit 1; }
rustc_version=$(rustc +stable --version)
clippy_version=$(cargo +stable clippy --version)
mkdir "$work/base" "$work/edits"
# No lint exemptions, no external dependencies and no test execution in scoring.
prepare() {
    local directory=$1
    mkdir -p "$directory/src"
    printf '[package]\nname = "refusal_yield"\nversion = "0.0.0"\nedition = "2024"\n' > "$directory/Cargo.toml"
}
for name in empty methods borrowed_dyn borrowed_callable generic_good effect values owned extra methods_views; do
    dir=$work/base/$name
    prepare "$dir"
    case $name in
        empty|methods|borrowed_dyn|borrowed_callable|generic_good|effect)
            fixture=tests/fixtures/authority_ceiling/$name.vva ;;
        *) fixture=tests/fixtures/spec_contracts_$name.vva ;;
    esac
    cp "$fixture" "$dir/main.vva"
    cp "$corpus/$name.rs" "$dir/src/main.rs"
done
for name in document_units schedule_units; do
    dir=$work/base/$name
    prepare "$dir"
    cp "examples/$name/"*.vva "$dir/"
    mv "$dir/whole.vva" "$dir/main.vva"
    cp "$corpus/$name/"*.rs "$dir/src/"
    cp "examples/$name/expected.txt" "$dir/expected.txt"
done
replace_once() {
    local file=$1 old=$2 new=$3 content before after
    content=$(<"$file")
    [[ $content == *"$old"* ]] || fail "missing seed text: $file: $old"
    before=${content%%"$old"*}
    after=${content#*"$old"}
    [[ $after != *"$old"* ]] || fail "ambiguous seed text: $file: $old"
    printf '%s%s%s\n' "$before" "$new" "$after" > "$file"
}
seed_commit() {
    git -C "$1" -c user.name="Refusal yield" -c user.email=benchmark@example.invalid \
        -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm "$2"
}
begin() {
    kind=$1 id=$2 program=$3 description=$4
    dir=$work/edits/$id
    [[ ! -e $dir ]] || fail "duplicate edit $id"
    prepare "$dir"
    cp "$work/base/$program/"*.vva "$dir/"
    cp "$work/base/$program/src/"*.rs "$dir/src/"
    if [[ $kind == meaning ]]; then
        git -C "$dir" init -q
        git -C "$dir" add -- "*.vva" src/
        seed_commit "$dir" "baseline"
    fi
    printf '%s\t%s\t%s\t%s\n' "$kind" "$id" "$program" "$description" > "$dir/seed.tsv"
}
lk() { replace_once "$dir/main.vva" "$1" "$2"; }
rs() { replace_once "$dir/src/main.rs" "$1" "$2"; }
lkf() { replace_once "$dir/$1.vva" "$2" "$3"; }
rsf() { replace_once "$dir/src/$1.rs" "$2" "$3"; }
changed() {
    local path=$1 pattern=$2 file
    for file in "$dir/$path"$pattern; do
        if ! cmp -s "$file" "$work/base/$program/$path${file##*/}"; then return 0; fi
    done
    return 1
}
end() {
    changed "" "*.vva" || fail "unchanged LK edit $id"
    changed "src/" "*.rs" || fail "unchanged Rust edit $id"
    if [[ $kind == meaning ]]; then
        [[ $description == refactor:* ]] || fail "missing refactor subject: $id"
        git -C "$dir" add -- "*.vva" src/
        seed_commit "$dir" "$description"
    fi
}
source "$corpus/edits.sh"
source "$corpus/broad-edits.sh"
# Static compiler errors count; crashes, timeouts and infrastructure errors do not.
lk_check() {
    local dir=$1 status=0
    timeout 180 "$compiler" check "$dir/main.vva" --library-dir "$library" --no-store \
        >"$dir/lk.out" 2>"$dir/lk.err" || status=$?
    case $status in
        0) echo accept ;;
        1) grep -Eq 'E_[A-Z_]+|[A-Z][0-9]{4}' "$dir/lk.err" || fail "unclassified LK error: $dir"; echo refuse ;;
        *) fail "LK check failed with status $status: $dir" ;;
    esac
}
rust_check() {
    local dir=$1 rust_status=0 clippy_status=0
    timeout 180 rustc +stable --edition=2024 --emit=metadata "$dir/src/main.rs" -o "$dir/main.rmeta" \
        >"$dir/rust.out" 2>"$dir/rust.err" || rust_status=$?
    timeout 180 cargo +stable clippy --offline --manifest-path "$dir/Cargo.toml" -- -D warnings \
        >"$dir/clippy.out" 2>"$dir/clippy.err" || clippy_status=$?
    [[ $rust_status == 0 || $rust_status == 1 ]] || fail "rustc failed with status $rust_status: $dir"
    [[ $clippy_status == 0 || $clippy_status == 101 ]] || fail "Clippy failed with status $clippy_status: $dir"
    if ((rust_status)); then grep -q '^error' "$dir/rust.err" || fail "unclassified rustc failure: $dir"; fi
    if ((clippy_status)); then grep -q '^error:' "$dir/clippy.err" || fail "unclassified Clippy failure: $dir"; fi
    if ((publish)); then
        printf '%s\t%s\n' "$rust_status" "$clippy_status" > "$dir/rust-status.tsv"
    fi
    if ((rust_status || clippy_status)); then echo refuse; else echo accept; fi
}
baseline() {
    local dir=$1 lk_result rust_result engine
    lk_result=$(lk_check "$dir")
    rust_result=$(rust_check "$dir")
    [[ $lk_result == accept && $rust_result == accept ]] || fail "baseline refusal: $dir"
    timeout 180 rustc +stable --edition=2024 "$dir/src/main.rs" -o "$dir/rust-bin"
    timeout 180 "$dir/rust-bin" >"$dir/rust-run.out" 2>"$dir/rust-run.err"
    [[ ! -s $dir/rust-run.err ]] || fail "unexpected Rust baseline stderr: $dir"
    local -a grants=()
    if [[ -f $dir/expected.txt ]]; then
        cmp "$dir/expected.txt" "$dir/rust-run.out" || fail "unexpected Rust baseline: $dir"
        grants=(--grant output)
    else
        [[ $(<"$dir/rust-run.out") == 42 ]] || fail "unexpected Rust baseline: $dir"
    fi
    for engine in native interpreter; do
        timeout 180 "$compiler" run "$dir/main.vva" --library-dir "$library" --no-store "${grants[@]}" --engine "$engine" \
            >"$dir/$engine.out" 2>"$dir/$engine.err"
        cmp "$dir/rust-run.out" "$dir/$engine.out"
        cmp "$dir/rust-run.err" "$dir/$engine.err"
    done
    echo "baseline parity: ${dir##*/}" >&2
}
certificate() {
    local dir=$1 kind=$2 program=$3 lk_result=$4 status=0
    if [[ -z $cert ]]; then echo unavailable; return; fi
    timeout 180 "$cert" certificate main.vva --against main.vva --source-dir "$dir" \
        --against-source-dir "$work/base/$program" --library-dir "$library" \
        --against-library-dir "$library" --no-store --format json --limit 100000 \
        >"$dir/cert.json" 2>"$dir/cert.err" || status=$?
    if ((status)); then
        [[ $status == 1 ]] || fail "certificate process failure ($status): $dir"
        if [[ $lk_result == refuse ]] && grep -Eq 'E_[A-Z_]+|[A-Z][0-9]{4}' "$dir/cert.err"; then
            echo not-admitted
        else
            echo error
        fi
        return
    fi
    jq -e '.version == 1 and .all_other_instances_identical and .counts.omitted == 0 and (.counts.by_kind | type == "object")' "$dir/cert.json" >/dev/null ||
        fail "invalid certificate: $dir"
    local query
    case $kind in
        authority) query='.counts.by_kind.authority > 0 or .counts.by_kind.ceiling > 0' ;;
        guard) query='.counts.by_kind.requires > 0 or .counts.by_kind.ensures > 0' ;;
        meaning) query='.counts.by_kind.instance > 0' ;;
        harmless) query='.counts.by_kind | any(.[]; . > 0)' ;;
    esac
    if jq -e "$query" "$dir/cert.json" >/dev/null; then echo reported; else echo silent; fi
}
policy_certificate() {
    local dir=$1 kind=$2 program=$3 cert_result=$4 status=0
    if [[ -z $cert ]]; then echo unavailable; return; fi
    local flag=--policy
    if [[ $kind == meaning || $kind == harmless ]]; then flag=--refactor; fi
    timeout 180 "$cert" certificate main.vva --against main.vva --source-dir "$dir" \
        --against-source-dir "$work/base/$program" --library-dir "$library" \
        --against-library-dir "$library" --no-store "$flag" --format json --limit 100000 \
        >"$dir/policy.json" 2>"$dir/policy.err" || status=$?
    case $status in
        0)
            jq -e '.version == 1 and .all_other_instances_identical and .counts.omitted == 0' "$dir/policy.json" >/dev/null ||
                fail "invalid policy certificate: $dir"
            if [[ $cert_result == not-admitted ]]; then echo error; else echo accept; fi ;;
        1)
            if grep -q '^E_CERTIFICATE_POLICY ' "$dir/policy.err"; then
                jq -e '.version == 1 and .all_other_instances_identical and .counts.omitted == 0' "$dir/policy.json" >/dev/null ||
                    fail "invalid refused policy certificate: $dir"
                echo refuse
            elif [[ $cert_result == not-admitted && ! -s $dir/policy.json ]] &&
                grep -Eq 'E_[A-Z_]+|[A-Z][0-9]{4}' "$dir/policy.err" &&
                cmp -s "$dir/cert.err" "$dir/policy.err"; then
                echo not-admitted
            else
                echo error
            fi ;;
        *) fail "policy process failure ($status): $dir" ;;
    esac
}
score() {
    local dir=$1 kind id program description lk_result rust_result cert_result policy_result
    IFS=$'\t' read -r kind id program description < "$dir/seed.tsv"
    lk_result=$(lk_check "$dir")
    rust_result=$(rust_check "$dir")
    cert_result=$(certificate "$dir" "$kind" "$program" "$lk_result")
    policy_result=$(policy_certificate "$dir" "$kind" "$program" "$cert_result")
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s' "$kind" "$id" "$program" "$description" "$lk_result" "$rust_result" "$cert_result" "$policy_result" > "$dir/result.tsv"
    if ((publish)); then
        [[ $cert_result != error && $policy_result != error ]] || fail "certificate or policy error: $dir"
        printf '\t' >> "$dir/result.tsv"
        cat "$dir/rust-status.tsv" >> "$dir/result.tsv"
    else
        printf '\n' >> "$dir/result.tsv"
    fi
    echo "$id: $lk_result / $rust_result / $cert_result / $policy_result" >&2
}
# Four independent workers at most. A worker failure aborts the next batch.
batch() {
    local task=$1 item pid failed=0
    shift
    local -a pids=()
    for item in "$@"; do
        "$task" "$item" &
        pids+=("$!")
        if (( ${#pids[@]} == 4 )); then
            for pid in "${pids[@]}"; do wait "$pid" || failed=1; done
            (( failed == 0 )) || return 1
            pids=()
        fi
    done
    for pid in "${pids[@]}"; do wait "$pid" || failed=1; done
    (( failed == 0 ))
}
if ((unit_mode)); then
    source "$root/bench/refusal-yield-units.sh"
    exit 0
fi
batch baseline "$work"/base/*
batch score "$work"/edits/*
{
    printf 'kind\tid\tprogram\tintent\tvelvalia\trust\tcertificate\tpolicy'
    if ((publish)); then printf '\trustc_exit\tclippy_exit'; fi
    printf '\n'
    cat "$work"/edits/*/result.tsv | LC_ALL=C sort
} > "$work/results.tsv"
if [[ -n ${REFUSAL_YIELD_RESULTS:-} ]]; then
    cp "$work/results.tsv" "$REFUSAL_YIELD_RESULTS"
fi
if [[ -n ${REFUSAL_YIELD_LOGS:-} ]]; then
    mkdir -p "$REFUSAL_YIELD_LOGS"
    for dir in "$work"/edits/* "$work"/base/*; do
        mkdir -p "$REFUSAL_YIELD_LOGS/${dir##*/}"
        find "$dir" -maxdepth 1 -type f \( -name '*.err' -o -name 'cert.json' -o -name 'policy.json' -o -name 'result.tsv' -o -name '*-run.out' -o -name 'native.out' -o -name 'interpreter.out' \) \
            -exec cp -t "$REFUSAL_YIELD_LOGS/${dir##*/}" {} +
    done
fi
if ((publish)); then
    printf '# Matched refusal yield\n\n'
else
    cat "$corpus/frozen.md"
    printf '\n## Broadened corpus\n\n'
fi
printf 'Main compiler source: `%s` (SHA-256 `%s`).\n\n' "$main_rev" "$(sha256sum "$compiler" | cut -d' ' -f1)"
printf 'Rust: `%s`; `%s`.\n\n' "$rustc_version" "$clippy_version"
if [[ -n $cert ]]; then
    printf 'Certificate branch compiler: `%s` (SHA-256 `%s`).\n\n' "$cert_rev" "$(sha256sum "$cert" | cut -d' ' -f1)"
else
    printf 'Certificate branch compiler not supplied; column unavailable.\n\n'
fi
if ((publish)); then
    cat <<TEXT
Regenerate from the repository root with an executable built from the recorded
compiler source revision (see [bootstrap](../README.md#bootstrap-and-use)):

\`\`\`sh
bench/refusal-yield.sh --publish target/velvalia $main_rev > docs/refusal-yield.md
\`\`\`

The command requires stable Rust, Clippy and jq. Set \`REFUSAL_YIELD_RESULTS\`
to retain the per-edit TSV. See [the paired fixtures and edits](../bench/refusal-yield-corpus/)
and [the earlier score](../bench/refusal-yield.md) for the historical measurements.

Each matched pair makes the same intended edit independently to the original
LK and Rust programs, not necessarily the same textual edit. All twelve unedited
baselines must pass both checkers and Clippy, and their native LK, interpreted LK
and Rust output must match. The Rust counterparts use ordinary standard-library
effects and runtime assertions for nontrivial contracts; rustc and Clippy (default
lints, warnings denied) are not asked to enforce authority ceilings, prove contracts
or compare behavior against the parent. Only baselines are executed. The intended
meaning changes and harmlessness of mutants are classified from source, not from an
execution oracle.

The policy uses \`--policy\` for new authority and weakened or removed guards, and
\`--refactor\` for changed checked meaning and intended harmless refactors. It counts
input admission refusals as well as refusals of admitted changes. The advisory
certificate reports changes; an advisory report alone is not a refusal. In the
table, authority operation rows are subsets of authority; the adverse total sums
authority, guard and meaning exactly once. Parentheses show input-admission refusals
and errors for advisory reports; for policy they show input-admission refusals,
admitted policy refusals and errors. The Rust columns report each tool separately.
Crashes, timeouts and certificate errors invalidate the published score.

This is a static, whole-source score on selected seeds, not a population estimate.
It does not prove general behavioral equivalence, authenticated unit-interface
selection, runtime safety of mutants or detection of arbitrary incorrect edits.

| Seed kind | velvalia check refused / total | rustc refused / total | Clippy refused / total | Advisory certificate reported / total (not admitted; errors) | Policy refused / total (not admitted; policy; errors) |
| --- | ---: | ---: | ---: | ---: | ---: |
TEXT
else
cat <<'TEXT'
The historical table above is frozen at its original compiler revisions. The following
table re-scores all original pairs and adds the document revision and eight-unit scheduling
programs. Whole-source checked roots use their original modules; Rust counterparts
retain the algorithms, document arena generations, validation, rendering, and
nontrivial contract assertions. The two larger baselines match their committed
expected text byte-for-byte on Rust, native LK and interpreted LK. Unit interface
selection is not part of this whole-source score. Mutants are not executed.
The new authority pairs include direct file reads/writes, process spawning,
TCP connection, and named environment reads; stderr rows retain the original pairs.
World acquisition and cleanup can add other host effects in the same edit.
Environment access is explicitly named; ambient environment enumeration is not supported.
Network connection is explicitly destination-scoped, not arbitrary ambient networking.
Authority breakdown rows are subsets of the authority total, grouped by intended
new host operation, not disjoint individual IR intrinsics.
Guard edits include weakened or removed preconditions and postconditions.
The certificate is advisory unless its policy flag is selected; policy acceptance
does not establish behavioral equivalence.
The score is conditioned on clean baselines, not a population estimate.

| Seed kind | velvalia check refused / total | rustc + Clippy refused / total | Certificate branch reported / total (not admitted; errors) | Policy refused / total (not admitted; policy; errors) |
| --- | ---: | ---: | ---: | ---: |
TEXT
fi
awk -F '\t' -v publish="$publish" '
function add(k) {
    n[k]++; l[k]+=($5=="refuse"); r[k]+=($6=="refuse"); c[k]+=($7=="reported");
    rc[k]+=($9!=0); cl[k]+=($10!=0);
    a[k]+=($7=="not-admitted"); e[k]+=($7=="error"); u[k]+=($7=="unavailable");
    p[k]+=($8=="refuse"); pa[k]+=($8=="not-admitted"); pe[k]+=($8=="error"); pu[k]+=($8=="unavailable")
}
NR>1 {
    add($1)
    if ($1!="harmless") add("adverse-total")
    if ($1=="authority") {
        op="stderr"
        if ($2 ~ /^broad-/) {split($2,parts,"-"); op=parts[2]}
        add("authority/" op)
    }
}
END {
    order="authority authority/stderr authority/read authority/write authority/spawn authority/network authority/environment guard meaning"
    if(publish) order=order " adverse-total"
    count=split(order " harmless",ks," ")
    for (i=1;i<=count;i++) { k=ks[i]; if(n[k]<1) exit 1
        if(k !~ /\// && n[k]<10) exit 1
        label=(k=="harmless"?"Harmless (false refusals / alerts)":k=="adverse-total"?"Adverse total":k)
        printf "| %s | %d / %d | ",label,l[k],n[k]
        if(publish) printf "%d / %d | %d / %d | ",rc[k],n[k],cl[k],n[k]; else printf "%d / %d | ",r[k],n[k]
        if(u[k]) printf "unavailable | "; else printf "%d / %d (%d; %d) | ",c[k],n[k],a[k],e[k]
        if(pu[k]) printf "unavailable |\n"; else printf "%d / %d (%d; %d; %d) |\n",p[k]+pa[k],n[k],pa[k],p[k],pe[k]
    }
}' "$work/results.tsv"
