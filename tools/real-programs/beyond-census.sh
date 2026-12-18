#!/usr/bin/env bash
# Beyond-Rust census: score each corpus entry by a right program that must be
# accepted (and, where it runs, print its expected output on both engines) and
# wrong twins that Rust accepts but velvalia must refuse before publication.
#
#   beyond       right accepted and every twin refused with its expected code
#   gap          right accepted but some twin publishes: not yet beyond Rust here
#   unsupported  the right program itself is refused or prints the wrong output
#   drift        a twin is refused for another reason, or a control is refused
#
# Gaps are the census's output, not failures. --check compares verdicts and
# production measurements with the recorded baseline in corpus.tsv.
set -euo pipefail

usage() { printf 'usage: beyond-census.sh [--check] [--corpus DIR] [ENTRY...]\n' >&2; exit 2; }
repo=$(cd -- "$(dirname -- "$0")/../.." && pwd)
corpus="$repo/tests/beyond-census"
check_baseline=no
selected=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --check) check_baseline=yes ;;
        --corpus) [[ $# -ge 2 ]] || usage; corpus=$2; shift ;;
        -*) usage ;;
        *) selected+=("$1") ;;
    esac
    shift
done
compiler=${VELVALIA_COMPILER:-"$repo/target/velvalia"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[[ -x $compiler ]] || { printf 'beyond-census: no compiler at %s\n' "$compiler" >&2; exit 2; }
library="$repo/library"
mkdir -p "$repo/target"
work=$(mktemp -d "$repo/target/beyond-census.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
umask 077
head -c 32 /dev/urandom > "$work/key"
mkdir "$work/store"

# header FILE NAME: the first annotated value in source or a sed edit.
header() { sed -nE "s%^(//|#) $2: %%p" "$1" | head -n 1; }
# Diagnostic code of the first located refusal, skipping E_BLOCKED follow-ups.
first_code() { grep -oE ': E_[A-Z_]+' "$1" | grep -v E_BLOCKED | head -n 1 | cut -c3- || true; }
# A standalone image without a Stderr grant reports its trap on Stdout.
first_trap() { cat -- "$@" | grep -oE ' R[0-9]{4} ' | head -n 1 | tr -d ' ' || true; }
# Expand $WORK in grant arguments and build the per-entry fixture tree.
grants() { local g; g=$(header "$1" run); printf '%s' "${g//\$WORK/$2}"; }
setup() {
    local spec item path content
    spec=$(header "$1" setup)
    for item in $spec; do
        path=${item%%=*}; content=${item#*=}
        mkdir -p "$2/$(dirname -- "$path")"
        printf '%s' "$content" > "$2/$path"
    done
}
# matches FILE LOG: the refusal carries the twin's expected code and, when the
# twin names one, its "// reason:" text, so an unrelated refusal is not credit.
matches() {
    local reason
    reason=$(header "$1" reason)
    [[ -z $reason ]] || grep -Fq -- "$reason" "$2"
}
hexout() { od -An -v -tx1 "$1" | tr -d ' \n'; }

# run_source FILE ENGINE OUT ERR: execute a single-file program with its grants.
run_source() {
    local file=$1 engine=$2 out=$3 err=$4 fixture
    fixture=$(mktemp -d "$work/run.XXXXXX")
    setup "$file" "$fixture"
    # shellcheck disable=SC2046
    (cd "$(dirname -- "$file")" && "$compiler" run "$(basename -- "$file")" --library-dir "$library" --no-store \
        --engine "$engine" $(grants "$file" "$fixture")) > "$out" 2> "$err"
}

# Single-file entry. Sets right/right_detail.
score_right_source() {
    local file=$1 base=$work/$id.right expected
    if ! (cd "$(dirname -- "$file")" && "$compiler" check "$(basename -- "$file")" --library-dir "$library" --no-store) \
        > "$base.check" 2>&1; then
        right=refused; right_detail=$(first_code "$base.check"); return
    fi
    expected=$(header "$file" expect)
    case "$expected" in
        "output "*)
            local engine
            for engine in native interpreter; do
                if ! run_source "$file" "$engine" "$base.$engine.out" "$base.$engine.err"; then
                    right=broken; right_detail="$engine:$(first_trap "$base.$engine.err" "$base.$engine.out")"; return
                fi
                if [[ $(hexout "$base.$engine.out") != "${expected#output }" ]]; then
                    right=broken; right_detail="$engine:output"; return
                fi
            done
            right=ok; right_detail=native+interpreter ;;
        check) right=ok; right_detail=check ;;
        *) printf 'beyond-census: %s: unsupported right expectation: %s\n' "$file" "$expected" >&2; exit 2 ;;
    esac
}

# Twin or control against a single file. Prints "status detail".
score_twin_source() {
    local file=$1 base=$work/$id.$(basename -- "$1" .vva) expected code
    expected=$(header "$file" expect)
    if (cd "$(dirname -- "$file")" && "$compiler" check "$(basename -- "$file")" --library-dir "$library" --no-store) \
        > "$base.check" 2>&1; then
        if [[ $expected == accept ]]; then printf 'accepted control\n'; return; fi
        # Publication succeeded: record what happens when the twin runs.
        if [[ -n $(header "$file" run) ]]; then
            if run_source "$file" native "$base.out" "$base.err"; then
                printf 'published runs:%s\n' "$(tr -d '\n' < "$base.out" | cut -c1-40)"
            else
                printf 'published trap:%s\n' "$(first_trap "$base.err" "$base.out")"
            fi
        else
            printf 'published -\n'
        fi
        return
    fi
    code=$(first_code "$base.check")
    if [[ $expected == "reject $code" ]] && matches "$file" "$base.check"; then printf 'refused %s\n' "$code"
    else printf 'other %s\n' "${code:-none}"; fi
}

# Unit entry: build the right graph, then rebuild with each replacement and the
# same store and output path. A refusal must keep the previous executable.
build_units() {
    local tree=$1 out=$2 log=$3 requirement
    local -a law=()
    requirement=$(header "$corpus/$id/right.units" require-unit-law)
    if [[ -n $requirement ]]; then law=(--require-unit-law "$requirement"); fi
    # shellcheck disable=SC2046
    (cd "$tree" && "$compiler" build-units "$(header "$corpus/$id/right.units" units)" --source-dir . \
        --library-dir "$library" --store "$work/store" --store-key "$work/key" \
        $(grants "$corpus/$id/right.units" "$work/$id.fixture") "${law[@]}" -o "$out") > "$log" 2>&1
}
score_right_units() {
    local expected tree=$work/$id.tree
    mkdir -p "$work/$id.fixture"
    setup "$corpus/$id/right.units" "$work/$id.fixture"
    case $(header "$corpus/$id/right.units" stage) in
        '') cp -R "$corpus/$id/units" "$tree" ;;
        compiler-check-units) sh "$repo/tools/stage-compiler-check-units.sh" "$tree" ;;
        *) printf 'beyond-census: unknown unit staging for %s\n' "$id" >&2; exit 2 ;;
    esac
    if ! build_units "$tree" "$work/$id.bin" "$work/$id.right.build"; then
        right=refused; right_detail=$(first_code "$work/$id.right.build"); return
    fi
    expected=$(header "$corpus/$id/right.units" expect)
    if ! "$work/$id.bin" > "$work/$id.right.out" 2> "$work/$id.right.err"; then
        right=broken; right_detail="native:$(first_trap "$work/$id.right.err" "$work/$id.right.out")"; return
    fi
    if [[ $(hexout "$work/$id.right.out") != "${expected#output }" ]]; then
        right=broken; right_detail=native:output; return
    fi
    right=ok; right_detail=build-units
}
score_twin_units() {
    local file=$1 name tree expected code before replace
    name=$(basename -- "${file%.*}")
    tree=$work/$id.$name.tree
    cp -R "$work/$id.tree" "$tree"
    replace="$tree/$(header "$file" replaces)"
    if [[ $file == *.sed ]]; then
        sed -f "$file" "$replace" > "$work/$id.$name.edit"
        if cmp -s "$replace" "$work/$id.$name.edit"; then
            printf 'other unapplied-edit\n'; return
        fi
        mv "$work/$id.$name.edit" "$replace"
    else
        cp "$file" "$replace"
    fi
    expected=$(header "$file" expect)
    before=$(sha256sum < "$work/$id.bin")
    if build_units "$tree" "$work/$id.bin" "$work/$id.$name.build"; then
        if [[ $expected == accept ]]; then printf 'accepted control\n'
        elif "$work/$id.bin" > "$work/$id.$name.out" 2> "$work/$id.$name.err"; then
            printf 'published runs:%s\n' "$(tr -d '\n' < "$work/$id.$name.out" | cut -c1-40)"
        else
            printf 'published trap:%s\n' "$(first_trap "$work/$id.$name.err" "$work/$id.$name.out")"
        fi
        # Restore the right image for the next replacement.
        if ! build_units "$work/$id.tree" "$work/$id.bin" "$work/$id.restore.build"; then
            printf 'beyond-census: could not restore the right image for %s\n' "$id" >&2
            cat "$work/$id.restore.build" >&2
            return 2
        fi
        return
    fi
    code=$(first_code "$work/$id.$name.build")
    [[ $(sha256sum < "$work/$id.bin") == "$before" ]] || code="$code,replaced-image"
    if [[ $expected == "reject $code" ]] && matches "$file" "$work/$id.$name.build"; then printf 'refused %s\n' "$code"
    else printf 'other %s\n' "${code:-none}"; fi
}

declare -A axis=() baseline=() measurement=() recorded_counts=()
while IFS=$'\t' read -r cid caxis cbase _ cmeasurement ccounts; do
    [[ $cid == id || -z $cid ]] && continue
    axis[$cid]=$caxis; baseline[$cid]=$cbase
    measurement[$cid]=$cmeasurement; recorded_counts[$cid]=$ccounts
done < "$corpus/corpus.tsv"

entries=()
if [[ ${#selected[@]} -gt 0 ]]; then
    entries=("${selected[@]}")
else
    for d in "$corpus"/*/; do entries+=("$(basename -- "$d")"); done
    if [[ ${#entries[@]} -ne ${#axis[@]} ]]; then
        printf 'beyond-census: corpus directory count differs from corpus.tsv\n' >&2
        exit 2
    fi
fi

printf 'entry\taxis\tright\ttwins_refused\tverdict\ttwins\tresiduals\n'
changed=0; declare -A totals
for id in "${entries[@]}"; do
    [[ -n ${axis[$id]:-} ]] || { printf 'beyond-census: %s is not listed in corpus.tsv\n' "$id" >&2; exit 2; }
    if [[ -n ${measurement[$id]} ]]; then
        if observation=$(bash "$repo/tools/real-programs/census-gaps.sh" "${measurement[$id]}" \
                       "$compiler" "$repo" "$corpus/$id" "$work/$id"); then
            IFS=$'\t' read -r right details counts <<< "$observation"
            verdict=gap
            if [[ $counts != "${recorded_counts[$id]}" ]]; then
                verdict=drift
                printf 'beyond-census: %s measured %s; expected %s\n' "$id" "$counts" "${recorded_counts[$id]}" >&2
            fi
        else
            verdict=drift right=control-failed details=- counts=-
        fi
        totals[$verdict]=$(( ${totals[$verdict]:-0} + 1 ))
        printf '%s\t%s\t%s\t-\t%s\t%s\t%s\n' "$id" "${axis[$id]}" "$right" "$verdict" "$details" "$counts"
        if [[ $verdict != "${baseline[$id]}" ]]; then changed=$((changed+1)); fi
        continue
    fi
    right=; right_detail=
    if [[ -f $corpus/$id/right.units ]]; then
        score_right_units; kind=units
    elif [[ -f $corpus/$id/right.vva ]]; then
        score_right_source "$corpus/$id/right.vva"; kind=source
    else
        printf 'beyond-census: %s has no right program\n' "$id" >&2
        exit 2
    fi
    refused=0; total=0; published=0; other=0; details=()
    for file in "$corpus/$id"/wrong-*.vva "$corpus/$id"/wrong-*.sed "$corpus/$id"/control-*.vva; do
        [[ -f $file ]] || continue
        if [[ $kind == units ]]; then
            if [[ $right == ok ]]; then result=$(score_twin_units "$file"); else result='other right-unavailable'; fi
        else
            result=$(score_twin_source "$file")
        fi
        name=$(basename -- "${file%.*}"); status=${result%% *}
        details+=("$name=${result// /:}")
        case "$name" in control-*) [[ $status == accepted ]] || other=$((other+1)); continue ;; esac
        total=$((total+1))
        case "$status" in refused) refused=$((refused+1)) ;; published) published=$((published+1)) ;; *) other=$((other+1)) ;; esac
    done
    if [[ $total -eq 0 ]]; then
        printf 'beyond-census: %s has no wrong twins\n' "$id" >&2
        exit 2
    fi
    if [[ $right != ok ]]; then verdict=unsupported
    elif [[ $other -gt 0 ]]; then verdict=drift
    elif [[ $published -gt 0 ]]; then verdict=gap
    else verdict=beyond; fi
    totals[$verdict]=$(( ${totals[$verdict]:-0} + 1 ))
    printf '%s\t%s\t%s\t%s/%s\t%s\t%s\t-\n' "$id" "${axis[$id]}" "$right${right_detail:+:$right_detail}" \
        "$refused" "$total" "$verdict" "${details[*]}"
    if [[ $verdict != "${baseline[$id]}" ]]; then
        changed=$((changed+1))
        printf 'beyond-census: %s verdict %s differs from baseline %s\n' "$id" "$verdict" "${baseline[$id]}" >&2
    fi
done
printf 'summary\tbeyond=%s gap=%s unsupported=%s drift=%s\n' "${totals[beyond]:-0}" "${totals[gap]:-0}" \
    "${totals[unsupported]:-0}" "${totals[drift]:-0}"
if [[ $check_baseline == yes && $changed -gt 0 ]]; then exit 1; fi
