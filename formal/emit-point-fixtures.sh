#!/usr/bin/env bash
# Generate full IR for the Lean witnesses, query the production checker, and
# compare the result or exact trap on both production engines.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# != 1 ]]; then echo "usage: $0 OUTPUT_DIR" >&2; exit 2; fi
compiler=$(realpath "${VELVALIA_COMPILER:-target/velvalia}")
mkdir -p "$1"
out=$(realpath "$1")
src="$out/source"
mkdir -p "$src"
cp formal/examples/points/*.vva "$src"
base="$src/range-base.vva"
sed '/    let mut s/i\    let n = n + 1usize;' "$base" > "$src/range-shadow.vva"
sed '/    let mut s/i\    let input = \&input[0usize..1usize];' "$base" > "$src/range-descriptor.vva"
sed 's/while k < n/while k <= n/' "$base" > "$src/range-branch.vva"
# The fixed-point compiler embeds its library. Emit from the source directory
# so canonical source paths and complete IR bytes survive checkout relocation.
cd "$src"
for fixture in range-base range-shadow range-descriptor range-branch d3a d3b; do
    "$compiler" ir "$fixture.vva" --no-store -o "$out/$fixture.vvair"
    "$compiler" check "$out/$fixture.vvair" --no-store
    if [[ $fixture == range-* ]]; then
        "$compiler" residual "$out/$fixture.vvair" --entry probe --no-store > "$out/$fixture.residual"
        # Independently link the numeric function and instruction offsets
        # in the production trap inventory to the exact projected read.
        awk -v source="\"$fixture.vva\"" '
            NR==FNR {
                if ($1=="fn") {fid++; pc=0; total=($2=="\"total\"")}
                if (/^@/) {
                    if (total && $2=="read" && $0 ~ / deref index [0-9]+$/) {
                        target=fid-1; site=pc
                        split(substr($1,2), loc, ":"); found++
                    }
                    pc++
                }
                next
            }
            $1=="site" && $2==target && $3==site && $4=="index-bounds" &&
                $5=="residual" && $7==loc[1] && $8==loc[2] && $9==source {matches++}
            END {exit !(found==1 && matches==1)}' "$out/$fixture.vvair" "$out/$fixture.residual"
    fi
done

# Keep full stdout/stderr per engine. For an index trap the production
# diagnostic names the line and the IR must have exactly one index on that line.
run_pair() {
    local fixture=$1 entry=$2 result=$3 line=${4:-} engine rc ir stem
    ir="$out/$fixture.vvair"
    if [[ $result == R0003 ]]; then
        awk -v loc="@$line:" 'index($1,loc)==1 && $2=="read" && $0 ~ / deref index [0-9]+$/ {n++}
                              END {exit n!=1}' "$ir"
    fi
    for engine in interpreter native; do
        stem="$out/$fixture.$entry.$engine"
        rc=0
        "$compiler" run "$ir" --engine "$engine" --entry "$entry" --no-store > "$stem.out" 2> "$stem.err" || rc=$?
        if [[ $result == 42 ]]; then
            [[ $rc == 0 && ! -s "$stem.err" ]]
            cmp <(printf '42\n') "$stem.out"
        else
            [[ $rc == 1 && ! -s "$stem.out" ]]
            if [[ $result == R0003 ]]; then
                grep -Fq "$fixture.vva:$line: R0003 index out of bounds" "$stem.err"
            else
                grep -Fq 'R0009 ' "$stem.err"
            fi
        fi
    done
    for suffix in out err; do
        cmp "$out/$fixture.$entry.interpreter.$suffix" "$out/$fixture.$entry.native.$suffix"
    done
    printf '%s %s: interpreter and native %s\n' "$fixture" "$entry" "$result"
}
run_pair range-base probe 42
run_pair range-shadow probe R0003 7
run_pair range-descriptor probe R0003 7
run_pair range-branch probe R0003 6
run_pair d3a probe 42
run_pair d3a reversed_probe 42
run_pair d3a trap R0009
run_pair d3b probe 42
run_pair d3b reversed_probe 42
run_pair d3b borrow_probe 42
run_pair d3b trap R0003 10

# Query rows are an external comparison. Lean never reads the query or store.
store=$(mktemp -d "$out/store.XXXXXX")
trap 'rm -rf "$store"' EXIT
head -c 32 /dev/urandom > "$store/key"
for fixture in d3a d3b; do
    source="$fixture.vva"
    indexopts=(--store "$store" --store-key "$store/key")
    "$compiler" build "$source" "${indexopts[@]}" --entry probe --index -o "$store/image"
    if [[ $fixture == d3a ]]; then
        scope=checked-call-site
        rule=guard-refined-lower-bound
    else
        scope=checked-index-site
        rule=guard-refined-slice-index-bound
    fi
    callers=(guard_true guard_false guard_rev_true guard_rev_false guard_bad)
    if [[ $fixture == d3b ]]; then callers+=(guard_borrow); fi
    for caller in "${callers[@]}"; do
        query="$out/$fixture.$caller.query"
        "$compiler" query "$source" "${indexopts[@]}" --kind contracts --id "$caller" > "$query"
        grep -q 'fact=contracts' "$query"
        count=$(grep -c "scope=$scope" "$query" || :)
        if [[ $caller == guard_bad ]]; then
            [[ $count == 0 ]]
        else
            [[ $count == 1 ]]
            # The indexed frontend and text emission must identify the same
            # call/index instruction in this caller, including its projection.
            if [[ $caller == guard_borrow ]]; then op=borrow; else op=read; fi
            pc=$(awk -v name="\"$caller\"" -v family="$fixture" -v op="$op" '
                $1=="fn" {active=($2==name); pc=0}
                active && /^@/ {
                    if ((family=="d3a" && $2=="call") ||
                        (family=="d3b" && $2==op && $0 ~ / deref index [0-9]+$/)) {
                        print pc; n++
                    }
                    pc++
                }
                END {exit n!=1}' "$out/$fixture.vvair")
            printf -v site '%016x' "$pc"
            if [[ $fixture == d3a ]]; then
                details='callee="ir:accept_four" parameter=0 bound=4 minimum=4'
            else
                details='descriptor=0 projection=1 index=3 minimum=4'
            fi
            grep -Fq "scope=$scope site=$site $details rule=$rule enforcement=runtime" "$query"
        fi
        printf '%s %s: %s production %s row(s)\n' "$fixture" "$caller" "$count" "$scope"
    done
done
