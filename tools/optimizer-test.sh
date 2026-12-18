#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=${1:-target/velvalia}
test_directory=$(mktemp -d target/optimizer-test.XXXXXX)
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if (( status != 0 )); then
        printf 'optimizer test failed; recent compiler diagnostics:\n' >&2
        while IFS= read -r log; do
            printf '%s\n' "$log" >&2
            tail -8 "$log" >&2
        done < <(ls -t "$test_directory"/*.log 2>/dev/null | head -3)
    fi
    rm -rf "$test_directory"
    exit "$status"
}
trap cleanup EXIT HUP INT TERM
umask 077
store="$test_directory/store"
key="$test_directory/key"
source_directory="$test_directory/source"
mkdir "$store" "$source_directory"
head -c 32 /dev/urandom > "$key"
cat > "$source_directory/main.vva" <<'SOURCE'
mod helper;
pub fn probe() -> i64 { helper::add(40) + 1 }
SOURCE
printf 'pub fn add(value: i64) -> i64 { value + 1 }\n' > "$source_directory/helper.vva"
cat > "$test_directory/invalid.vvair" <<'IR'
velvalia-ir 1
type "()" unit
type "bool" bool
type "i32" int 32 signed
type "i64" int 64 signed
type "usize" int 64 unsigned
type "u8" int 8 unsigned
type "f64" f64
fn "probe" 0 3
local "result" 3 let
@1 return 0
endfn
IR
fail() { printf 'optimizer: %s\n' "$*" >&2; exit 1; }
field() {
    sed -n "s/.*\"$2\":\\([0-9][0-9]*\\).*/\\1/p" "$1" |
        awk '{ count += $1 } END { print count + 0 }'
}
build() {
    local label=$1
    shift
    "$compiler" build main.vva --source-dir "$source_directory" --no-library --entry probe \
        --stats -o "$test_directory/result" "$@" \
        > "$test_directory/$label.out" 2> "$test_directory/$label.log"
}
cached_build() {
    local label=$1
    shift
    build "$label" --store "$store" --store-key "$key" "$@"
}
without_images() { find "$store" -maxdepth 1 -name 'inputs-image-*' -type f -delete; }

# A rejected original cannot acquire authority through a valid replacement.
for pass in cold warm; do
    if "$compiler" build "$test_directory/invalid.vvair" --entry probe --inline-limit 64 \
        --store "$store" --store-key "$key" --stats -o "$test_directory/invalid-image" \
        > "$test_directory/reject-$pass.out" 2> "$test_directory/reject-$pass.log"; then
        fail "invalid original was admitted"
    fi
    grep -q E_MOVE "$test_directory/reject-$pass.log" || fail "original rejection changed"
    (( $(field "$test_directory/reject-$pass.log" inline_attempts) == 0 )) ||
        fail "optimizer ran before original admission"
    test ! -e "$test_directory/invalid-image" || fail "rejected original produced an image"
done

# Ordinary selection must retain a keyed original when a constructor would
# cross its seal: a sealed member stays a call outside its type, so it is not
# even attempted. A warm hit skips the checker, so also change the same input.
mkdir "$test_directory/sealed"
sealed="$test_directory/sealed/probe.vvair"
cp bench/compiler-admission/sealed.vvair "$sealed"
sealed_build() {
    local label=$1
    shift
    "$compiler" build probe.vvair --source-dir "$test_directory/sealed" --entry probe \
        --stats -o "$test_directory/result" "$@" \
        > "$test_directory/$label.out" 2> "$test_directory/$label.log"
}
sealed_build sealed-original --no-store --no-opt
cp "$test_directory/result" "$test_directory/original"
sealed_cached() {
    sealed_build "$1" --inline-limit 64 --store "$store" --store-key "$key"
}
sealed_cached sealed-cold
(( $(field "$test_directory/sealed-cold.log" inline_accepted) == 0 &&
   $(field "$test_directory/sealed-cold.log" inline_rejected) == 0 )) || fail "seal crossing attempted"
cmp "$test_directory/result" "$test_directory/original"
sealed_cached sealed-warm
(( $(field "$test_directory/sealed-warm.log" build_reused) == 1 &&
   $(field "$test_directory/sealed-warm.log" check_attempts) == 0 )) || fail "fallback image was not reused"
cmp "$test_directory/result" "$test_directory/original"
sed 's/^seal-members 7 0$/seal-members 7 0 1/' bench/compiler-admission/sealed.vvair > "$sealed"
sealed_cached sealed-changed
(( $(field "$test_directory/sealed-changed.log" build_reused) == 0 &&
   $(field "$test_directory/sealed-changed.log" inline_accepted) == 1 )) || fail "new membership ignored"
cp "$test_directory/result" "$test_directory/granted"
sealed_build sealed-direct --no-store --inline-limit 64
cmp "$test_directory/result" "$test_directory/granted"

# IR and authority are observations of the original. Interpretation stays its
# independent oracle even when native code is selected from a checked candidate.
for command in ir authority; do
    "$compiler" "$command" main.vva --source-dir "$source_directory" --no-library --entry probe --no-opt \
        > "$test_directory/$command-zero"
    "$compiler" "$command" main.vva --source-dir "$source_directory" --no-library --entry probe --inline-limit 64 \
        > "$test_directory/$command-inline"
    cmp "$test_directory/$command-zero" "$test_directory/$command-inline"
done
for engine in interpreter native; do
    "$compiler" run main.vva --source-dir "$source_directory" --no-library --entry probe \
        --engine "$engine" --inline-limit 64 \
        > "$test_directory/value-$engine" 2> "$test_directory/value-$engine.log"
    test "$(cat "$test_directory/value-$engine")" = 42 || fail "$engine value changed"
done
cmp "$test_directory/value-interpreter" "$test_directory/value-native"
build plain-zero --inline-limit 0
cp "$test_directory/result" "$test_directory/expected-zero"
build plain-inline --inline-limit 64
(( $(field "$test_directory/plain-inline.log" inline_accepted) > 0 )) ||
    fail "small candidate was not admitted"
(( $(field "$test_directory/plain-inline.log" inline_calls) > 0 )) ||
    fail "small candidate removed no calls"
(( $(field "$test_directory/plain-inline.log" checked_local_reused) > 0 )) ||
    fail "candidate admission reused no unchanged original proof"
cp "$test_directory/result" "$test_directory/expected-inline"
if cmp -s "$test_directory/expected-zero" "$test_directory/expected-inline"; then
    fail "admitted inlining did not change native bytes"
fi

# None, Some(0), and Some(64) have distinct complete-image and observation keys.
# --no-opt is the same exact option as --inline-limit 0.
for setting in default zero inline; do
    options=()
    case "$setting" in
        zero) options=(--inline-limit 0) ;;
        inline) options=(--inline-limit 64) ;;
    esac
    cached_build "$setting-cold" "${options[@]}"
    (( $(field "$test_directory/$setting-cold.log" build_reused) == 0 )) ||
        fail "$setting replayed a different inline setting"
    cp "$test_directory/result" "$test_directory/$setting-expected"
    cached_build "$setting-warm" "${options[@]}"
    (( $(field "$test_directory/$setting-warm.log" build_reused) > 0 )) ||
        fail "$setting complete image was not reused"
    cmp "$test_directory/$setting-expected" "$test_directory/result"
done
cmp "$test_directory/expected-zero" "$test_directory/zero-expected"
cmp "$test_directory/expected-inline" "$test_directory/inline-expected"
cached_build no-opt --no-opt
(( $(field "$test_directory/no-opt.log" build_reused) > 0 )) ||
    fail "--no-opt did not retain the explicit zero identity"
cmp "$test_directory/expected-zero" "$test_directory/result"

# Force assembly from independently cached fragments, both with and without
# sampled address metadata. The same output path binds the profile prefix.
without_images
cached_build inline-fragments --inline-limit 64
(( $(field "$test_directory/inline-fragments.log" emitted_reused) > 0 )) ||
    fail "optimized fragments were not reused"
cmp "$test_directory/expected-inline" "$test_directory/result"
build profile-reference --inline-limit 64 --profile
cp "$test_directory/result" "$test_directory/expected-profile"
cached_build profile-cold --inline-limit 64 --profile
cmp "$test_directory/expected-profile" "$test_directory/result"
without_images
cached_build profile-warm --inline-limit 64 --profile
(( $(field "$test_directory/profile-warm.log" emitted_reused) > 0 )) ||
    fail "profiled optimized fragments were not reused"
cmp "$test_directory/expected-profile" "$test_directory/result"

printf 'run\tprobe\tmain.vva\n' > "$test_directory/batch"
for setting in default zero inline; do
    options=()
    case "$setting" in
        zero) options=(--inline-limit 0) ;;
        inline) options=(--inline-limit 64) ;;
    esac
    for pass in cold warm; do
        "$compiler" batch "$test_directory/batch" --source-dir "$source_directory" --no-library \
            --engines native,interpreter --roundtrip --store "$store" --store-key "$key" --stats \
            "${options[@]}" > "$test_directory/batch-$setting-$pass.out" \
            2> "$test_directory/batch-$setting-$pass.log"
        grep -q '"checkStatus":0,"status":0,"stdoutHex":"34320a"' "$test_directory/batch-$setting-$pass.out" ||
            fail "$setting batch did not execute the original value"
    done
    (( $(field "$test_directory/batch-$setting-cold.log" test_reused) == 0 )) ||
        fail "$setting reused another setting's execution"
    (( $(field "$test_directory/batch-$setting-warm.log" test_reused) > 0 )) ||
        fail "$setting did not reuse its verified execution"
    cmp "$test_directory/batch-$setting-cold.out" "$test_directory/batch-$setting-warm.out"
done

# Test the ordinary residual report on admitted numeric instructions. A literal
# may exclude a branch even in a loop, while an unknown condition cannot.
cat > "$source_directory/branches.vva" <<'SOURCE'
pub fn probe(flag: bool, other: bool, n: usize) -> usize {
    let mut result = n;
    if true { result = n; } else { result = n + 11; }
    while flag {
        if false { result = result + 21; }
        if other { break; }
        result = result + 31;
    }
    if other { result = result + 41; }
    result
}
SOURCE
"$compiler" ir branches.vva --source-dir "$source_directory" --no-library --entry probe \
    --no-store -o "$test_directory/branches.vvair"
"$compiler" residual "$test_directory/branches.vvair" --entry probe \
    --no-store -o "$test_directory/branches.report"
awk -F '\t' '
    $1=="site" && $4=="checked-arithmetic" {
        count++
        if ($5=="discharged" && ($7==3 || $7==5)) discharged++
        if ($5=="residual" && ($7==7 || $7==9)) residual++
    }
    END {exit !(count==4 && discharged==2 && residual==2)}
' "$test_directory/branches.report" || fail "literal Boolean edges changed the wrong trap sites"

# Strict bounds concern the same descriptor and the same current index.
slice_guards=tests/fixtures/residual_slice_guards.vva
for entry in before in_loop in_while after_write other_descriptor addressed partial_join; do
    "$compiler" residual "$slice_guards" --entry "$entry" --no-library \
        --no-store -o "$test_directory/$entry.report"
    awk -F '\t' -v entry="$entry" '
        $1=="site" && $4=="index-bounds" {
            count++
            if ($5=="discharged") proved++
        }
        END {
            if (entry=="before" || entry=="in_while") exit !(count==1 && proved==1)
            if (entry=="in_loop") exit !(count==2 && proved==2)
            exit !(count==1 && proved==0)
        }
    ' "$test_directory/$entry.report" || fail "$entry has the wrong slice-bound disposition"
done

# A proven strict bound permits one addition to the same current index.
for entry in advance advance_after_write larger_step; do
    "$compiler" ir "$slice_guards" --entry "$entry" --no-library \
        --no-store -o "$test_directory/$entry.vvair"
    "$compiler" residual "$test_directory/$entry.vvair" --entry "$entry" \
        --no-store -o "$test_directory/$entry.report"
    awk -F '\t' -v entry="$entry" '
        $1=="site" && $4=="checked-arithmetic" {
            count++
            if ($5=="discharged") proved++
        }
        END {exit !(count==1 && proved+0==(entry=="advance"))}
    ' "$test_directory/$entry.report" || fail "$entry has the wrong slice-advance disposition"
done

# A half-open range requires ordered endpoints and the original extent.
slice_ranges=tests/fixtures/residual_slice_ranges.vva
for entry in prefix suffix wrong_descriptor backwards nested; do
    "$compiler" ir "$slice_ranges" --entry "$entry" --no-library \
        --no-store -o "$test_directory/range-$entry.vvair"
    "$compiler" residual "$test_directory/range-$entry.vvair" --entry "$entry" \
        --no-store -o "$test_directory/range-$entry.report"
    awk -F '\t' -v entry="$entry" '
        $1=="site" && $4=="range-bounds" {
            count++
            if ($5=="discharged") proved++
        }
        END {
            if (entry=="prefix" || entry=="suffix") exit !(count==1 && proved==1)
            if (entry=="nested") exit !(count==2 && proved==1)
            exit !(count==1 && proved==0)
        }
    ' "$test_directory/range-$entry.report" || fail "$entry has the wrong slice-range disposition"
done

# A strict scalar bound proves a successor but conveys no slice extent.
word_advance=tests/fixtures/residual_word_advance.vva
for check in count_until:checked-arithmetic:1 reversed:checked-arithmetic:1 \
    weak_bound:checked-arithmetic:0 changed:checked-arithmetic:0 under_wrong_limit:index-bounds:0; do
    entry=${check%%:*}
    kind_and_expected=${check#*:}
    kind=${kind_and_expected%:*}
    expected=${kind_and_expected#*:}
    "$compiler" ir "$word_advance" --entry "$entry" --no-library \
        --no-store -o "$test_directory/word-$entry.vvair"
    "$compiler" residual "$test_directory/word-$entry.vvair" --entry "$entry" \
        --no-store -o "$test_directory/word-$entry.report"
    awk -F '\t' -v kind="$kind" -v expected="$expected" '
        $1=="site" && $4==kind {
            count++
            if ($5=="discharged") proved++
        }
        END {exit !(count==1 && proved+0==expected)}
    ' "$test_directory/word-$entry.report" || fail "$entry has the wrong scalar-bound disposition"
done

# A copied field has its own extent, independent of other fields.
projected_slice=tests/fixtures/residual_projected_slice.vva
for entry in copied different_field; do
    "$compiler" ir "$projected_slice" --entry "$entry" --no-library \
        --no-store -o "$test_directory/field-$entry.vvair"
    "$compiler" residual "$test_directory/field-$entry.vvair" --entry "$entry" \
        --no-store -o "$test_directory/field-$entry.report"
    awk -F '\t' -v entry="$entry" '
        $1=="site" && $4=="index-bounds" {
            count++
            if ($5=="discharged") proved++
        }
        END {exit !(count==1 && proved+0==(entry=="copied"))}
    ' "$test_directory/field-$entry.report" || fail "$entry has the wrong copied-field disposition"
done

# Check exact unsigned operations on their admitted guard paths.
word_range=tests/fixtures/residual_word_range.vva
for check in checked_difference:checked-arithmetic:1 unchecked_difference:checked-arithmetic:0 \
    checked_shift:shift:1 unchecked_shift:shift:0 \
    checked_divisor:division-remainder:1 unchecked_divisor:division-remainder:0 \
    checked_sum:checked-arithmetic:1 unchecked_sum:checked-arithmetic:0 \
    checked_product:checked-arithmetic:1 unchecked_product:checked-arithmetic:0; do
    entry=${check%%:*}
    kind_and_expected=${check#*:}
    kind=${kind_and_expected%:*}
    expected=${kind_and_expected#*:}
    "$compiler" ir "$word_range" --entry "$entry" --no-library \
        --no-store -o "$test_directory/word-range-$entry.vvair"
    "$compiler" residual "$test_directory/word-range-$entry.vvair" --entry "$entry" \
        --no-store -o "$test_directory/word-range-$entry.report"
    awk -F '\t' -v kind="$kind" -v expected="$expected" '
        $1=="site" && $4==kind { count++; proved+=($5=="discharged") }
        END {exit !(count==1 && proved==expected)}
    ' "$test_directory/word-range-$entry.report" || fail "$entry has the wrong unsigned-bound disposition"
done

"$compiler" ir "$word_range" --entry checked_range --no-library \
    --no-store -o "$test_directory/word-range-checked_range.vvair"
"$compiler" residual "$test_directory/word-range-checked_range.vvair" --entry checked_range \
    --no-store -o "$test_directory/word-range-checked_range.report"
awk -F '\t' '
    $1=="site" && $2==10 && $3==48 && $4=="range-bounds" && $5=="discharged" { found++ }
    END {exit !(found==1)}
' "$test_directory/word-range-checked_range.report" || fail "weak endpoint guards omitted the checked range"

# Follow normal checked arithmetic results into exact subsequent instructions.
decimal_source=tests/fixtures/residual_decimal.vva
for entry in bounded_prefix loose_prefix changed_digit full_width; do
    "$compiler" ir "$decimal_source" --entry "$entry" --no-library \
        --no-store -o "$test_directory/decimal-$entry.vvair"
    "$compiler" residual "$test_directory/decimal-$entry.vvair" --entry "$entry" \
        --no-store -o "$test_directory/decimal-$entry.report"
done
awk -F '	' '
    $1=="site" && $4=="checked-arithmetic" {
        sites++
        bounded+=($2==0 && ($3==34 || $3==36) && $5=="discharged")
        loose+=($2==1 && (($3==34 && $5=="discharged") || ($3==36 && $5=="residual")))
        overwritten+=($2==2 && (($3==40 && $5=="discharged") || ($3==42 && $5=="residual")))
        full_width+=($2==3 && $3==17 && $5=="discharged")
    }
    END {exit !(sites==7 && bounded==2 && loose==2 && overwritten==2 && full_width==1)}
' "$test_directory/decimal-bounded_prefix.report" "$test_directory/decimal-loose_prefix.report" \
    "$test_directory/decimal-changed_digit.report" "$test_directory/decimal-full_width.report" \
    || fail "wrong unsigned result evidence at decimal arithmetic sites"

# Loop boundaries preserve only relations between immutable parameter extents.
extent_source=tests/fixtures/residual_extents.vva
for entry in equal_extents one_coherent_pair one_order; do
    "$compiler" ir "$extent_source" --entry "$entry" --no-library \
        --no-store -o "$test_directory/extents-$entry.vvair"
    "$compiler" residual "$test_directory/extents-$entry.vvair" --entry "$entry" \
        --no-store -o "$test_directory/extents-$entry.report"
done
awk -F '\t' '
    $1=="site" && $4=="index-bounds" {
        equality+=($2==0 && ($3==34 || $3==36) && $5=="discharged")
        unrelated+=($2==1 && $3==37 && $5=="residual")
        known+=($2==1 && $3==35 && $5=="discharged")
        order+=($2==2 && ($3==34 || $3==36) && $5=="discharged")
        sites++
    }
    END {exit !(sites==6 && equality==2 && unrelated==1 && known==1 && order==2)}
' "$test_directory/extents-equal_extents.report" "$test_directory/extents-one_coherent_pair.report" \
    "$test_directory/extents-one_order.report" || fail "wrong index evidence for related parameter extents"

# A closed representation checks creation and every preserving writer.
cursor_source=tests/fixtures/residual_cursor.vva
"$compiler" ir "$cursor_source" --entry closed --no-store -o "$test_directory/cursor.vvair"
"$compiler" residual "$test_directory/cursor.vvair" --entry closed --no-store -o "$test_directory/cursor.report"
awk -F '\t' '
    $1=="cursor-invariant" { type=$2; invariants++ }
    $1=="cursor-site" && $2==type {
        writes++
        constructor+=($3==1 && $4==2)
        transition+=($3==2 && $4==27)
    }
    $1=="site" && $2==2 && $5=="discharged" {
        before+=($3==6 && $4=="checked-arithmetic")
        after+=($3==24 && $4=="checked-arithmetic")
        range+=($3==33 && $4=="range-bounds")
    }
    END {exit !(invariants==1 && writes==2 && constructor==1 && transition==1 &&
        before==1 && after==1 && range==1)}
' "$test_directory/cursor.report" || fail "closed cursor lacks exact representation or slice evidence"

# Add a separate writer that cannot preserve the invariant for all input sizes.
sed '/let mut cursor = Cursor::new(bytes);/a\    cursor.reset();' \
    "$cursor_source" > "$source_directory/unproved_cursor.vva"
cat >> "$source_directory/unproved_cursor.vva" <<'SOURCE'

impl<'a> Cursor<'a> {
    fn reset(&mut self) -> Option<usize> {
        self.at = 1usize;
        Some(0usize)
    }
}
SOURCE
"$compiler" ir "$source_directory/unproved_cursor.vva" --entry closed \
    --no-store -o "$test_directory/unproved-cursor.vvair"
"$compiler" residual "$test_directory/unproved-cursor.vvair" --entry closed \
    --no-store -o "$test_directory/unproved-cursor.report"
awk -F '\t' '
    $1=="cursor-invariant" || $1=="cursor-site" { evidence++ }
    $1=="site" && $2==3 && $5=="residual" {
        before+=($3==6 && $4=="checked-arithmetic")
        after+=($3==24 && $4=="checked-arithmetic")
        range+=($3==33 && $4=="range-bounds")
    }
    END {exit !(evidence==0 && before==1 && after==1 && range==1)}
' "$test_directory/unproved-cursor.report" || fail "unproved writer retained cursor evidence"

# A copied bounds check reports the callee's source file and source line in the
# native trap record. Compare raw records, before the driver renders a path.
cat > "$source_directory/main.vva" <<'SOURCE'
mod helper;
pub fn probe(_errors: Stderr) -> i64 { helper::fail(1) }
SOURCE
cat > "$source_directory/helper.vva" <<'SOURCE'
pub fn fail(index: usize) -> i64 {
    let values = [42i64];
    values[index]
}
SOURCE
"$compiler" residual main.vva --source-dir "$source_directory" --no-library --entry probe -o "$test_directory/trap-residual.report"
awk -F '\t' -v path="$source_directory/helper.vva" '$1=="site" && $4=="index-bounds" && $5=="residual" && $7==3 && $9=="\"" path "\"" {found=1} END {exit !found}' "$test_directory/trap-residual.report" || fail "copied bounds trap has no residual instruction"
for limit in 0 64; do
    build "trap-$limit" --inline-limit "$limit" --grant _errors
    if "$test_directory/result" > "$test_directory/trap-$limit.out" 2> "$test_directory/trap-$limit.raw"; then
        fail "bounds trap returned success"
    fi
    grep -q "$source_directory/helper.vva:3: R0003 " "$test_directory/trap-$limit.raw" ||
        fail "raw cross-file trap lost its source"
done
(( $(field "$test_directory/trap-64.log" inline_accepted) > 0 )) ||
    fail "cross-file trap candidate was not admitted"
cmp "$test_directory/trap-0.raw" "$test_directory/trap-64.raw"

# Lexical custom-message identity survives an earlier copied callee, including
# authenticated closed-test replay. Compare complete records across both policies.
cat > "$source_directory/main.vva" <<'SOURCE'
mod helper;
pub fn probe() -> i64 { helper::alpha() }
fn zeta() -> i64 { panic!("zeta"); 0 }
SOURCE
cat > "$source_directory/helper.vva" <<'SOURCE'
pub fn alpha() -> i64 {
    panic!("alpha");
    42
}
SOURCE
for limit in 0 64; do
    for pass in cold warm; do
        "$compiler" batch "$test_directory/batch" --source-dir "$source_directory" --no-library \
            --engines native,interpreter --roundtrip --inline-limit "$limit" \
            --store "$store" --store-key "$key" --stats \
            > "$test_directory/messages-$limit-$pass.out" 2> "$test_directory/messages-$limit-$pass.log"
        grep -q '"checkStatus":0,"status":1' "$test_directory/messages-$limit-$pass.out" ||
            fail "closed custom trap did not terminate as a language trap"
        grep -q 'R0016 alpha' "$test_directory/messages-$limit-$pass.out" ||
            fail "custom trap lost its exact lexical identity"
    done
    (( $(field "$test_directory/messages-$limit-warm.log" test_reused) > 0 )) ||
        fail "complete custom trap was not reused"
    cmp "$test_directory/messages-$limit-cold.out" "$test_directory/messages-$limit-warm.out"
done
cmp "$test_directory/messages-0-cold.out" "$test_directory/messages-64-cold.out"

# Interpreted World programs embed the selected, rechecked native self-image.
for engine in native interpreter; do
    "$compiler" run tests/fixtures/world/self_spawn.vva --engine "$engine" --inline-limit 64 --stats \
        > "$test_directory/self-$engine.out" 2> "$test_directory/self-$engine.log"
    test "$(cat "$test_directory/self-$engine.out")" = 42 || fail "$engine self-image changed"
    (( $(field "$test_directory/self-$engine.log" inline_accepted) > 0 )) ||
        fail "$engine self-image did not use an admitted candidate"
done
cmp "$test_directory/self-native.out" "$test_directory/self-interpreter.out"

# Seed warming never contributes to these accepted/executed rewrite counters.
"$compiler" mutate 1701 128 --jobs 1 --inline-limit 64 --store "$store" --store-key "$key" \
    -o "$test_directory/mutation" > "$test_directory/mutation.out" 2> "$test_directory/mutation.log"
grep -q '0 findings;' "$test_directory/mutation.out" || fail "optimized mutant disagreed with original model"
grep -Eq '[1-9][0-9]* accepted, [1-9][0-9]* executed' "$test_directory/mutation.out" ||
    fail "mutation smoke executed no admitted rewrites"
grep -Eq '[1-9][0-9]* local body proofs' "$test_directory/mutation.out" ||
    fail "mutation candidate admission reused no original proofs"
printf 'ok optimizer (original admission and oracle, exact options, proof reuse, native/profile identity, cross-file traps, self-image, executed mutations)\n'
