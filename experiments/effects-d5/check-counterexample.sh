#!/bin/bash
# A known counterexample must still exhibit the particular measured violation.
set -euo pipefail
[[ $# == 3 ]] || { echo 'usage: check-counterexample.sh KIND TRACE DIAGNOSTIC' >&2; exit 2; }
root=$(cd "$(dirname "$0")" && pwd)
case "$1" in
    missing-rollback|pending-loser) ;;
    *) echo "unknown effects-d5 counterexample: $1" >&2; exit 1;;
esac
cmp -s "$root/expected/$1.trace" "$2" ||
    { echo "effects-d5 counterexample trace mismatch: $1" >&2; exit 1; }
cmp -s "$root/expected/$1.diagnostic" "$3" ||
    { echo "effects-d5 counterexample diagnostic mismatch: $1" >&2; exit 1; }
