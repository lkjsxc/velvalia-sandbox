# Sourced by refusal-yield.sh --units; shares the original seed generation,
# Rust witness and whole-source baseline runner. No mutant is executed.
shopt -s inherit_errexit
export LC_ALL=C
umask 077
seeds=(
    broad-environment-bounded
    broad-guard-later
    broad-meaning-document-title
    broad-harmless-schedule-rename
)

new_store() {
    mkdir "$1"
    head -c 32 /dev/urandom > "$1/key"
    mkdir "$1/store"
    store=(--store "$1/store" --store-key "$1/key")
}
unit_check() {
    local source=$1 log=$2
    timeout 180 "$compiler" check-units units.vva --source-dir "$source" \
        --library-dir "$library" "${store[@]}" >"$log.out" 2>"$log.err"
}
unit_baseline() {
    local dir=$1 phase total
    baseline "$dir"
    case ${dir##*/} in
        document_units) total=2 ;;
        schedule_units) total=8 ;;
        *) fail "unexpected unit baseline: $dir" ;;
    esac
    new_store "$dir/baseline-store"
    for phase in cold warm; do
        timeout 180 "$compiler" build-units units.vva --source-dir "$dir" \
            --library-dir "$library" "${store[@]}" --grant output --stats \
            -o "$dir/unit-$phase" >"$dir/unit-$phase.stats" 2>"$dir/unit-$phase.err"
        if grep -qvE "^VELVALIA_(STATS|STORE_IO) " "$dir/unit-$phase.err"; then fail "unexpected baseline build stderr: $dir/$phase"; fi
        case $phase in
            cold) grep -Fq "checked=$total reused=0 emitted=$total" "$dir/unit-$phase.stats" ;;
            warm) grep -Fq "checked=0 reused=$total emitted=0" "$dir/unit-$phase.stats" ;;
        esac || fail "unexpected baseline unit selection: $dir/$phase"
        timeout 180 "$dir/unit-$phase" >"$dir/unit-$phase.out" 2>"$dir/unit-$phase.run.err"
        cmp "$dir/rust-run.out" "$dir/unit-$phase.out"
        cmp "$dir/rust-run.err" "$dir/unit-$phase.run.err"
    done
    cmp "$dir/unit-cold" "$dir/unit-warm"
    echo "authenticated native baseline parity: ${dir##*/} (cold and warm)" >&2
}

# A process error is not a refusal. Require located source diagnostics, not
# certificate/store failures, and an independent admission check. The known
# authority seed's actual ceiling violation is additionally verified below.
source_refusal() {
    # Only located language diagnostics are admissible evidence. In particular
    # I/O, unit selection/linkage, IR and certificate failures are not scores.
    awk '
        /:[0-9]+:[0-9]+: E_(AUTHORITY|BORROW|CAPABILITY|CONST|CONTRACT|CONTROL|DYN|ENTRY|FORMAT|GENERIC|GENERIC_ARGS|LEX|MOVE|NAME|PARSE|PRIVACY|RECURSION|TRAIT|TYPE|UNSUPPORTED) / { source++; next }
        /:[0-9]+:[0-9]+: E_BLOCKED / { next }
        { bad++ }
        END { exit !(source && !bad) }
    ' "$1"
}
valid_report() {
    jq -e '.version == 1 and .all_other_instances_identical and .counts.omitted == 0
        and .counts.parent_instances == (.counts.identical + .counts.modified + .counts.removed)
        and .counts.candidate_instances == (.counts.identical + .counts.modified + .counts.added)' "$1" >/dev/null
}
# Classify direct policy result against the independent check. A refused policy
# on admitted input must still carry a complete valid certificate.
verdict() {
    local admission=$1 status=$2 log=$3 check=$4
    case $status in
        0)
            [[ $admission == accept && ! -s $log.err ]] &&
                valid_report "$log.json" || fail "invalid accepted certificate: $log"
            echo accept ;;
        1)
            if [[ $admission == refuse && ! -s $log.json ]] && source_refusal "$log.err" &&
                cmp -s <(sed -E 's/^.*:[0-9]+:[0-9]+: //' "$check.err") \
                       <(sed -E 's/^.*:[0-9]+:[0-9]+: //' "$log.err"); then
                echo admission
            elif [[ $admission == accept ]] && grep -q '^E_CERTIFICATE_POLICY ' "$log.err" &&
                ! grep -qv '^E_CERTIFICATE_POLICY ' "$log.err" && valid_report "$log.json"; then
                echo policy
            else
                fail "unclassified certificate failure: $log"
            fi ;;
        *) fail "certificate process failed ($status): $log" ;;
    esac
}
admission() {
    local status=$1 log=$2
    case $status in
        0) [[ ! -s $log.err ]] || fail "unexpected checker stderr: $log"; echo accept ;;
        1) source_refusal "$log.err" || fail "unclassified checker failure: $log"; echo refuse ;;
        *) fail "checker process failed ($status): $log" ;;
    esac
}
score_units() {
    local dir=$1 kind id program description parent flag status input whole cold warm phase
    local rust_result rustc_status clippy_status result total
    IFS=$'\t' read -r kind id program description < "$dir/seed.tsv"
    parent=$work/base/$program
    case $program in document_units) total=2 ;; schedule_units) total=8 ;; *) fail "unknown unit program: $program" ;; esac
    flag=--policy
    [[ $kind != meaning && $kind != harmless ]] || flag=--refactor

    rust_result=$(rust_check "$dir")
    IFS=$'\t' read -r rustc_status clippy_status < "$dir/rust-status.tsv"
    # The frozen Rust edits are expected to pass. Nonzero results must be
    # genuine language/lint diagnostics, not e.g. a Cargo lock or disk error.
    if ((rustc_status)); then
        grep -Eq '^error\[E[0-9]{4}\]:' "$dir/rust.err" || fail "unclassified Rust failure: $dir"
    fi
    if ((clippy_status)); then
        grep -Eq '^error\[E[0-9]{4}\]:|clippy::' "$dir/clippy.err" || fail "unclassified Clippy failure: $dir"
    fi
    status=0
    timeout 180 "$compiler" check "$dir/main.vva" --library-dir "$library" --no-store \
        >"$dir/whole-check.out" 2>"$dir/whole-check.err" || status=$?
    input=$(admission "$status" "$dir/whole-check")
    status=0
    timeout 180 "$compiler" certificate main.vva --against main.vva --source-dir "$dir" \
        --against-source-dir "$parent" --library-dir "$library" --against-library-dir "$library" \
        --no-store "$flag" --format json --limit 100000 \
        >"$dir/whole.json" 2>"$dir/whole.err" || status=$?
    whole=$(verdict "$input" "$status" "$dir/whole" "$dir/whole-check")

    mkdir "$dir/unit-candidate" "$dir/unit-edit"
    cp "$parent/"*.vva "$dir/unit-candidate/"
    cp "$dir/"*.vva "$dir/unit-edit/"
    # The frozen environment edit is in whole/main.vva, which is NOT a unit.
    # Project the same capability argument and operation onto the actual entry
    # app::main, under the identical stdout-only ceiling.
    if [[ $id == broad-environment-bounded ]]; then
        replace_once "$dir/unit-edit/app.vva" 'pub fn main(mut output: Stdout) {' \
            'pub fn main(mut output: Stdout, mut value: Environment) { let _ = value.get();'
    fi
    for phase in cold warm; do
        new_store "$dir/$phase-check-store"
        cp "$parent/"*.vva "$dir/unit-candidate/"
        if [[ $phase == warm ]]; then
            unit_check "$parent" "$dir/warm-parent"
            unit_check "$dir/unit-candidate" "$dir/warm-original"
            for log in "$dir/warm-parent" "$dir/warm-original"; do
                [[ ! -s $log.err ]] && grep -Eq "^VELVALIA_UNITS checked=[0-9]+ reused=[0-9]+ emitted=0 total=$total$" "$log.out" ||
                    fail "unconfirmed warm population: $log"
            done
        fi
        cp "$dir/unit-edit/"*.vva "$dir/unit-candidate/"
        status=0
        unit_check "$dir/unit-candidate" "$dir/$phase-check" || status=$?
        input=$(admission "$status" "$dir/$phase-check")
        # Cold policy must begin from an empty authenticated store, not the
        # store populated by the independent admission check. Warm policy
        # uses the store above, including the mutated candidate if admitted.
        if [[ $phase == cold ]]; then new_store "$dir/cold-policy-store"; fi
        status=0
        timeout 180 "$compiler" certificate units.vva --against units.vva --unit-builds \
            --source-dir "$dir/unit-candidate" --against-source-dir "$parent" \
            --library-dir "$library" --against-library-dir "$library" "${store[@]}" \
            "$flag" --format json --limit 100000 \
            >"$dir/$phase.json" 2>"$dir/$phase.err" || status=$?
        result=$(verdict "$input" "$status" "$dir/$phase" "$dir/$phase-check")
        printf -v "$phase" '%s' "$result"
        if [[ $id == broad-environment-bounded && $input == refuse ]]; then
            grep -q 'E_AUTHORITY .*environment_copy' "$dir/$phase-check.err" &&
                grep -q 'E_AUTHORITY .*environment_copy' "$dir/$phase.err" ||
                fail "environment admission did not identify the gained effect: $dir/$phase"
        fi
    done
    if [[ $id == broad-environment-bounded && $whole == admission ]]; then
        grep -q 'E_AUTHORITY .*environment_copy' "$dir/whole-check.err" &&
            grep -q 'E_AUTHORITY .*environment_copy' "$dir/whole.err" ||
            fail "whole environment admission did not identify the gained effect"
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$kind" "$id" "$program" "$rustc_status" "$clippy_status" "$whole" "$cold" "$warm" >"$dir/unit-result.tsv"
    echo "$id: Rust $rust_result / whole $whole / unit cold $cold / unit warm $warm" >&2
}

batch unit_baseline "$work/base/document_units" "$work/base/schedule_units"
# Isolated stores per seed, four workers at most, identical source roots for
# warm admission and certificate selection.
paths=()
for id in "${seeds[@]}"; do paths+=("$work/edits/$id"); done
batch score_units "${paths[@]}"
printf 'kind\tseed\tprogram\trustc_exit\tclippy_exit\twhole\tunit_cold\tunit_warm\n' >"$work/unit-results.tsv"
for dir in "${paths[@]}"; do cat "$dir/unit-result.tsv" >>"$work/unit-results.tsv"; done
if [[ -n ${REFUSAL_YIELD_RESULTS:-} ]]; then cp "$work/unit-results.tsv" "$REFUSAL_YIELD_RESULTS"; fi
if [[ -n ${REFUSAL_YIELD_UNIT_LOGS:-} ]]; then
    mkdir -p "$REFUSAL_YIELD_UNIT_LOGS"
    for dir in "${paths[@]}" "$work/base/document_units" "$work/base/schedule_units"; do
        dest=$REFUSAL_YIELD_UNIT_LOGS/${dir##*/}
        mkdir -p "$dest"
        for log in "$dir/"*.err "$dir/"*.out "$dir/"*.json "$dir/"*.stats; do
            [[ ! -f $log ]] || cp "$log" "$dest/"
        done
    done
fi
cat <<TEXT
# Matched refusal yield — authenticated units

Compiler source: \`$main_rev\` (SHA-256 \`$(sha256sum "$compiler" | cut -d' ' -f1)\`).

Rust: \`$rustc_version\`; \`$clippy_version\`.

Regenerate from the repository root containing this scorer, using an executable
built from the recorded compiler revision:

\`\`\`sh
bench/refusal-yield.sh --units target/velvalia $main_rev > docs/refusal-yield-units.md
\`\`\`

Four preselected pairs from the existing [corpus](../bench/refusal-yield-corpus/broad-edits.sh);
the [published whole-source score](refusal-yield.md) is unchanged. Both unedited
programs pass Rust and default Clippy with warnings denied, whole-source native
and interpreter execution, and authenticated native unit builds (cold and warm).
Every output matches the committed expected text; stderr is empty and the cold
and warm unit images are byte-identical. Only baselines are executed. There is
no separate unit interpreter; the existing unit test uses the whole-source
interpreter for parity.

Whole-source policy compares the original frozen mutation with its parent without
a store. Unit policy compares the corresponding manifests with a fresh random
authentication key and isolated store per seed/phase. Cold certificate selection
starts with an empty store (independent admission uses a different empty store).
Warm admission checks both unchanged roots before editing the candidate in place,
then checks the edited root; warm certificate selection uses that same store.
The environment seed modifies the whole wrapper, which is not in the unit
manifest. Its unit projection inserts the identical Environment parameter and
get operation at app::main, under the same stdout-only ceiling. Other mutations
are applied unchanged to their original units.

Authority and guard use --policy; meaning and harmless use --refactor.
Admission means an independently confirmed source diagnostic before certification;
policy means an admitted input refused with E_CERTIFICATE_POLICY and a complete
JSON certificate. Other failures abort rather than score a refusal. Accept
means structural policy acceptance, not behavioral equivalence. The Rust
columns are static rustc and Clippy verdicts. This small selected subset is
not a population estimate and does not exercise arbitrary unit-interface changes.
In particular the authority seed is a ceiling violation at admission, not an
admitted effect gain that exercises the certificate policy. The guard seed
removes the later function's lower-bound postcondition.

| Seed | rustc | Clippy | Whole (no store) | Unit cold | Unit warm |
| --- | --- | --- | --- | --- | --- |
TEXT
awk -F '\t' 'NR>1 {
    printf "| %s | %s | %s | %s | %s | %s |\n",$2,($4==0?"accept":"refuse"),($5==0?"accept":"refuse"),$6,$7,$8
}' "$work/unit-results.tsv"
printf '\nWhole/unit disagreements (including admission versus policy):\n\n'
awk -F '\t' 'NR>1 && ($6!=$7 || $6!=$8) { print "- " $2 ": whole " $6 ", cold " $7 ", warm " $8; n++ } END { if (!n) print "None." }' "$work/unit-results.tsv"
printf '\nCold/warm disagreements:\n\n'
awk -F '\t' 'NR>1 && $7!=$8 { print "- " $2 ": cold " $7 ", warm " $8; n++ } END { if (!n) print "None." }' "$work/unit-results.tsv"
