#!/bin/sh
# Shared inventory-aware axiom audit runner.
#
#   LEAN=/path/to/lean-4.19.0/bin/lean LEAN_PATH=ISOLATED_OLEAN_DIR \
#     sh formal/check-axioms.sh IMPORTS_FILE EXPECTED_NAMES_FILE OUTPUT_PREFIX
#
# IMPORTS_FILE lists exact module names, EXPECTED_NAMES_FILE one fully
# qualified declaration per line; both come from the calling suite's single
# literal contract. The runner generates OUTPUT_PREFIX.lean importing the
# modules and printing exactly one `#print axioms` per expected name followed
# by the framing line `VVA_AXIOM_AUDIT_END 1 N`, runs it once, keeps Lean's
# real exit status, and passes the complete log to the strict record parser
# formal/check-axiom-records.awk. The marker is framing, not proof evidence.
set -u

here=$(cd "$(dirname "$0")" && pwd)
parser=$here/check-axiom-records.awk

refuse() {
    printf 'axiom audit: %s\n' "$1" >&2
    exit 1
}

[ "$#" -eq 3 ] || refuse "usage: check-axioms.sh IMPORTS_FILE EXPECTED_NAMES_FILE OUTPUT_PREFIX"
imports=$1
names=$2
prefix=$3
[ -n "${LEAN:-}" ] || refuse "set LEAN to a Lean 4.19.0 executable"
[ -n "${LEAN_PATH:-}" ] || refuse "set LEAN_PATH to the suite's isolated module directory"
[ -f "$imports" ] || refuse "missing imports file"
[ -f "$names" ] || refuse "missing expected names file"

version=$("$LEAN" --version 2>&1) || refuse "cannot run $LEAN"
case $version in
    *"version 4.19.0"*) ;;
    *) refuse "expected Lean 4.19.0, got: $version" ;;
esac

# Exact, nonempty, duplicate-free, LF-terminated inputs (the read loops below
# would silently drop an unterminated last line). The parser re-validates names.
for input in "$imports" "$names"; do
    [ -z "$(tail -c 1 "$input")" ] || refuse "$input does not end with a line feed"
done
awk '
    BEGIN { bad = 0 }
    !/^[A-Z][A-Za-z0-9_]*([.][A-Za-z_][A-Za-z0-9_]*)*$/ { print "axiom audit: malformed import: " $0 > "/dev/stderr"; bad = 1 }
    seen[$0]++ { print "axiom audit: duplicate import: " $0 > "/dev/stderr"; bad = 1 }
    END { if (NR == 0) { print "axiom audit: empty imports" > "/dev/stderr"; bad = 1 }; exit bad }
' "$imports" || exit 1
awk '
    BEGIN { bad = 0 }
    !/^[A-Za-z_][A-Za-z0-9_]*([.][A-Za-z_][A-Za-z0-9_]*)*$/ { print "axiom audit: malformed name: " $0 > "/dev/stderr"; bad = 1 }
    seen[$0]++ { print "axiom audit: duplicate name: " $0 > "/dev/stderr"; bad = 1 }
    END { if (NR == 0) { print "axiom audit: empty expected inventory" > "/dev/stderr"; bad = 1 }; exit bad }
' "$names" || exit 1

count=$(awk 'END { print NR }' "$names")
source=$prefix.lean
log=$prefix.log
{
    while IFS= read -r module; do
        printf 'import %s\n' "$module"
    done < "$imports"
    while IFS= read -r name; do
        printf '#print axioms %s\n' "$name"
    done < "$names"
    printf '#print "VVA_AXIOM_AUDIT_END 1 %s"\n' "$count"
} > "$source" || refuse "cannot write $source"

"$LEAN" "$source" > "$log" 2>&1
status=$?
if [ "$status" -ne 0 ]; then
    tail -n 20 "$log" >&2
    refuse "Lean exited with status $status"
fi
awk -f "$parser" "$names" "$log" || refuse "log rejected: $log"
