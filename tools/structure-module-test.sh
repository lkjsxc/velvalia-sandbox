#!/usr/bin/env bash
# New external-module projections stay absent until a complete checked transaction.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=${1:-target/velvalia}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler";; esac
fixture=$(mktemp -d "$PWD/target/compiler-module-projection.XXXXXX")
trap 'rm -rf "$fixture"' EXIT HUP INT TERM
head -c 32 /dev/urandom > "$fixture/key"
cases=0
reset_source() {
    rm -rf "$fixture/source"
    mkdir "$fixture/source"
    printf '%s\n' 'mod keep;' 'fn main() -> i64 { keep::value() }' > "$fixture/source/main.vva"
    printf '%s\n' '// untouched: π' 'pub fn value() -> i64 { 1i64 }' > "$fixture/source/keep.vva"
    cp "$fixture/source/keep.vva" "$fixture/keep-before"
    common=(main.vva --source-dir "$fixture/source" --no-library --no-store)
}
snapshot() {
    (cd "$fixture/source"
     find . -name '*.vva' -printf '%y %p %l\n' | LC_ALL=C sort
     find . -type f -name '*.vva' -print0 | LC_ALL=C sort -z | xargs -0 sha256sum)
}
edit() {
    "$compiler" edit "${common[@]}" --request "$fixture/request" "$@" > "$fixture/plan" 2> "$fixture/error"
}
applied() {
    edit --store-key "$fixture/key" || { cat "$fixture/error" >&2; exit 1; }
    grep -q 'mode=apply' "$fixture/plan"
    test ! -e "$fixture/source/.velvalia-edit.pending"
    test -z "$(find "$fixture/source" -name '*.velvalia-next' -print -quit)"
    cmp "$fixture/source/keep.vva" "$fixture/keep-before"
    cases=$((cases + 1))
}
refuse() {
    snapshot > "$fixture/before"
    if timeout --kill-after=2s 60s "$compiler" edit "${common[@]}" --request "$fixture/request" --store-key "$fixture/key" > "$fixture/plan" 2> "$fixture/error"; then
        printf 'unexpected accepted module projection\n' >&2; exit 1
    else
        code=$?
        test "$code" -ne 124
        test "$code" -ne 137
    fi
    snapshot > "$fixture/after"
    cmp "$fixture/before" "$fixture/after"
    grep -Fq "${1:-E_EDIT_}" "$fixture/error"
    test ! -e "$fixture/source/.velvalia-edit.pending"
    test -z "$(find "$fixture/source" -name '*.velvalia-next' -print -quit)"
    cases=$((cases + 1))
}
reset_source
cat > "$fixture/request" <<'JSON'
{"version":1,"operations":[{"op":"add-item","id":"crate","source":"pub mod child;","projection":{"path":"child.vva","source":"pub fn value() -> i64 { 42i64 }\n"}},{"op":"replace-body","id":"main","source":"{ child::value() }"}]}
JSON
snapshot > "$fixture/before"
edit --dry-run || { cat "$fixture/error" >&2; exit 1; }
snapshot > "$fixture/after"
cmp "$fixture/before" "$fixture/after"
grep -q 'mode=dry-run' "$fixture/plan"
grep -q 'file before=absent after=' "$fixture/plan"
test ! -e "$fixture/source/child.vva"
test ! -e "$fixture/source/.velvalia-edit.lock"
cases=$((cases + 1))
applied
test "$("$compiler" run "$fixture/source/main.vva" --no-library --no-store)" = 42
grep -q 'file before=absent after=' "$fixture/plan"

# Empty external modules retain their real loaded file without child-item guesses.
printf '%s\n' '{"version":1,"operations":[{"op":"add-item","id":"crate","source":"pub mod empty;","projection":{"path":"empty.vva","source":""}}]}' > "$fixture/request"
applied
test -f "$fixture/source/empty.vva"
test ! -s "$fixture/source/empty.vva"
printf '%s\n' '{"version":1,"operations":[{"op":"add-item","id":"empty","source":"pub fn value() -> i64 { 7i64 }"},{"op":"replace-body","id":"main","source":"{ empty::value() }"}]}' > "$fixture/request"
applied
test "$("$compiler" run "$fixture/source/main.vva" --no-library --no-store)" = 7

# The loader's inline, direct-file and mod.vva directory rules remain distinct.
reset_source
printf '%s\n' 'mod keep;' 'mod inline {}' 'pub mod direct;' 'pub mod nested;' 'fn main() -> i64 { 0i64 }' > "$fixture/source/main.vva"
: > "$fixture/source/direct.vva"
mkdir "$fixture/source/inline" "$fixture/source/direct" "$fixture/source/nested"
: > "$fixture/source/nested/mod.vva"
cat > "$fixture/request" <<'JSON'
{"version":1,"operations":[{"op":"add-item","id":"inline","source":"pub mod first;","projection":{"path":"inline/first.vva","source":"pub fn value() -> i64 { 10i64 }"}},{"op":"add-item","id":"direct","source":"pub mod second;","projection":{"path":"direct/second.vva","source":"pub fn value() -> i64 { 20i64 }"}},{"op":"add-item","id":"nested","source":"pub mod third;","projection":{"path":"nested/third.vva","source":"pub fn value() -> i64 { 12i64 }"}},{"op":"replace-body","id":"main","source":"{ inline::first::value() + direct::second::value() + nested::third::value() }"}]}
JSON
applied
test "$("$compiler" run "$fixture/source/main.vva" --no-library --no-store)" = 42

reset_source
mkdir "$fixture/source/created"
printf '%s\n' '{"version":1,"operations":[{"op":"add-item","id":"crate","source":"pub mod created;","projection":{"path":"created/mod.vva","source":"pub fn value() -> i64 { 42i64 }"}},{"op":"replace-body","id":"main","source":"{ created::value() }"}]}' > "$fixture/request"
applied
test "$("$compiler" run "$fixture/source/main.vva" --no-library --no-store)" = 42

# Each refusal preserves all source bytes and every special leaf.
reset_source
while IFS= read -r request; do
    printf '%s\n' "$request" > "$fixture/request"
    refuse
done <<'JSON'
{"version":1,"operations":[{"op":"add-item","id":"crate","source":"pub mod child;","projection":{"path":"child.vva","source":"pub fn value() -> i64 { false }"}}]}
{"version":1,"operations":[{"op":"add-item","id":"crate","source":"pub mod child;","projection":{"path":"wrong.vva","source":""}}]}
{"version":1,"operations":[{"op":"add-item","id":"crate","source":"pub mod child;","projection":{"path":"../child.vva","source":""}}]}
{"version":1,"operations":[{"op":"add-item","id":"crate","source":"pub mod child;","projection":{"path":"/child.vva","source":""}}]}
{"version":1,"operations":[{"op":"add-item","id":"crate","source":"pub mod child;","projection":{"path":"child/mod.vva","source":""}}]}
{"version":1,"operations":[{"op":"add-item","id":"crate","source":"pub fn ordinary() {}","projection":{"path":"child.vva","source":""}}]}
JSON
test ! -e "$fixture/source/child"
printf '%s\n' '{"version":1,"operations":[{"op":"add-item","id":"crate","source":"pub mod occupied;","projection":{"path":"occupied.vva","source":""}}]}' > "$fixture/request"
for kind in empty text dangling fifo directory; do
    case "$kind" in
        empty) : > "$fixture/source/occupied.vva";;
        text) printf '%s\n' 'pub fn retained() -> i64 { 91i64 }' > "$fixture/source/occupied.vva";;
        dangling) ln -s absent-target "$fixture/source/occupied.vva";;
        fifo) mkfifo "$fixture/source/occupied.vva";;
        directory) mkdir "$fixture/source/occupied.vva";;
    esac
    refuse
    if test "$kind" = directory; then rmdir "$fixture/source/occupied.vva"; else rm "$fixture/source/occupied.vva"; fi
done
mkdir "$fixture/source/occupied"
printf '%s\n' '// existing alternative' > "$fixture/source/occupied/mod.vva"
refuse
test ! -e "$fixture/source/occupied.vva"

# Equal basenames in distinct retained parent inodes are ordinary valid edits.
reset_source
printf '%s\n' 'mod keep;' 'mod left {}' 'mod right {}' 'fn main() -> i64 { 0i64 }' > "$fixture/source/main.vva"
mkdir "$fixture/source/left" "$fixture/source/right"
printf '%s\n' '{"version":1,"operations":[{"op":"add-item","id":"left","source":"pub mod child;","projection":{"path":"left/child.vva","source":""}},{"op":"add-item","id":"right","source":"pub mod child;","projection":{"path":"right/child.vva","source":""}}]}' > "$fixture/request"
applied
test -f "$fixture/source/left/child.vva"
test -f "$fixture/source/right/child.vva"

# Parent aliases must refuse for new and existing slots before a durable intent.
# Descendant opens refuse an in-root directory link with ELOOP (40) on every host.
reset_source
printf '%s\n' 'mod keep;' 'mod left {}' 'mod right {}' 'fn main() -> i64 { 0i64 }' > "$fixture/source/main.vva"
mkdir "$fixture/source/left"
ln -s left "$fixture/source/right"
printf '%s\n' '{"version":1,"operations":[{"op":"add-item","id":"left","source":"pub mod child;","projection":{"path":"left/child.vva","source":""}},{"op":"add-item","id":"right","source":"pub mod child;","projection":{"path":"right/child.vva","source":""}}]}' > "$fixture/request"
refuse 'errno 40'
printf '%s\n' 'mod keep;' 'mod left;' 'mod right;' 'fn main() -> i64 { left::value() + right::value() }' > "$fixture/source/main.vva"
printf '%s\n' 'pub fn value() -> i64 { 1i64 }' > "$fixture/source/left/mod.vva"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"left::value","source":"{ 21i64 }"},{"op":"replace-body","id":"right::value","source":"{ 22i64 }"}]}' > "$fixture/request"
# A source that names the link cannot load at all: edit's regular-input route
# opens the linked parent with no link following, so it refuses as a source error.
refuse 'E_IO open regular input failed (errno 40)'
# Even an operation that does not name the linked module refuses the same way.
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"left::value","source":"{ 21i64 }"}]}' > "$fixture/request"
refuse 'E_IO open regular input failed (errno 40)'
if "$compiler" run "$fixture/source/main.vva" --no-library --no-store >/dev/null 2>"$fixture/error"; then exit 1; fi
grep -q 'errno 40' "$fixture/error"

# Aliases discovered only by the candidate also invalidate the original overlay.
reset_source
printf '%s\n' 'mod keep;' 'mod left;' 'fn main() -> i64 { left::value() }' > "$fixture/source/main.vva"
mkdir "$fixture/source/left"
ln -s left "$fixture/source/right"
printf '%s\n' 'pub fn value() -> i64 { 1i64 }' > "$fixture/source/left/mod.vva"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"left::value","source":"{ 21i64 }"},{"op":"add-item","id":"crate","source":"mod right;"},{"op":"replace-body","id":"main","source":"{ left::value() + right::value() }"}]}' > "$fixture/request"
refuse 'errno 40'
test "$("$compiler" run "$fixture/source/main.vva" --no-library --no-store)" = 1

# A captured negative library probe can alias a new source-module leaf.
reset_source
printf '%s\n' 'mod keep;' 'mod left {}' 'fn main() -> i64 { 0i64 }' > "$fixture/source/main.vva"
mkdir "$fixture/source/left"
ln -s left "$fixture/source/library"
printf '%s\n' 'pub fn retained() -> i64 { 0i64 }' > "$fixture/source/left/lib.vva"
common=(main.vva --source-dir "$fixture/source" --library-dir "$fixture/source/library" --no-store)
printf '%s\n' '{"version":1,"operations":[{"op":"add-item","id":"left","source":"pub mod read_io;","projection":{"path":"left/read_io.vva","source":"pub fn value() -> i64 { 42i64 }"}}]}' > "$fixture/request"
refuse 'E_EDIT_PARENT_ALIAS'
test ! -e "$fixture/source/left/read_io.vva"

# Final symlink dependencies cannot hide a differently named changed-file alias.
reset_source
mv "$fixture/source/keep.vva" "$fixture/source/real.vva"
ln -s real.vva "$fixture/source/keep.vva"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"main","source":"{ 2i64 }"}]}' > "$fixture/request"
# edit admits each input leaf O_PATH|O_NOFOLLOW and fstat sees the link itself,
# so the final link refuses as a nonregular leaf (EINVAL) before any data read.
refuse 'keep.vva:1:1: E_IO open regular input failed (errno 22)'

# Adding a library body promotes all definitions even after demanded-only reuse.
reset_source
mkdir "$fixture/source/library" "$fixture/store"
printf '%s\n' 'pub fn retained() -> i64 { 0i64 }' > "$fixture/source/library/lib.vva"
common=(main.vva --source-dir "$fixture/source" --library-dir "$fixture/source/library" --store "$fixture/store")
for pass in 1 2; do
    "$compiler" check "${common[@]}" --store-key "$fixture/key" --inline-limit 0 --stats > "$fixture/warm" 2> "$fixture/warm-stats"
done
grep -Eq 'front_reused[^0-9]*[1-9][0-9]*' "$fixture/warm-stats"
printf '%s\n' '{"version":1,"operations":[{"op":"add-item","id":"std","source":"pub mod extra;","projection":{"path":"library/extra.vva","source":"pub fn unused<T>(value: T) -> i64 { missing() }"}}]}' > "$fixture/request"
refuse
grep -q 'E_EDIT_CHECK' "$fixture/error"
grep -q 'missing' "$fixture/error"
printf '%s\n' '{"version":1,"operations":[{"op":"add-item","id":"std","source":"pub mod extra;","projection":{"path":"library/extra.vva","source":"pub fn value() -> i64 { 42i64 }"}},{"op":"replace-body","id":"main","source":"{ std::extra::value() }"}]}' > "$fixture/request"
applied
grep -q 'library-validation=all' "$fixture/plan"
test "$("$compiler" run "$fixture/source/main.vva" --library-dir "$fixture/source/library" --no-store)" = 42

# Replay can introduce one actual loaded module; its selected-root meaning must match.
reset_source
mkdir "$fixture/desired"
cp "$fixture/source/keep.vva" "$fixture/desired/keep.vva"
printf '%s\n' 'mod keep;' 'pub mod added;' 'fn main() -> i64 { added::value() }' > "$fixture/desired/main.vva"
printf '%s\n' 'pub fn value() -> i64 { 42i64 }' > "$fixture/desired/added.vva"
"$compiler" edit "${common[@]}" --against "$fixture/desired/main.vva" --store-key "$fixture/key" > "$fixture/plan" 2> "$fixture/error" || { cat "$fixture/error" >&2; exit 1; }
grep -Eq '^replay desired=([0-9a-f]{64}) candidate=\1 verified=true operations=[1-9][0-9]*$' "$fixture/plan"
grep -q 'file before=absent after=' "$fixture/plan"
cmp "$fixture/source/added.vva" "$fixture/desired/added.vva"
cmp "$fixture/source/keep.vva" "$fixture/keep-before"
test "$("$compiler" run "$fixture/source/main.vva" --no-library --no-store)" = 42
test ! -e "$fixture/source/.velvalia-edit.pending"
cases=$((cases + 1))
printf 'ok external module projections: %s dry/apply/refusal/replay observations\n' "$cases"
