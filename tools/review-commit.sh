#!/usr/bin/env bash
# Compare checked compiler revisions with one compiler and their own libraries.
set -euo pipefail
cd "$(dirname "$0")/.."
candidate=HEAD
format=human
if [[ ${1:-} == --note ]]; then
    shift
    if (( $# < 1 || $# > 4 )); then
        echo "usage: tools/review-commit.sh --note PARENT [CANDIDATE [COMPILER [ROW_LIMIT]]]" >&2
        exit 2
    fi
    format=note
    candidate=${2:-HEAD}
    compiler=${3:-target/velvalia}
    limit=${4:-27}
else
    if (( $# < 1 || $# > 3 )); then
        echo "usage: tools/review-commit.sh PARENT [COMPILER [ROW_LIMIT]]" >&2
        exit 2
    fi
    compiler=${2:-target/velvalia}
    limit=${3:-27}
fi
parent=$(git rev-parse --verify --end-of-options "$1^{commit}")
candidate=$(git rev-parse --verify --end-of-options "$candidate^{commit}")
compiler=$(realpath -- "$compiler")
if [[ ! $limit =~ ^[0-9]+$ ]]; then
    echo "ROW_LIMIT must be a nonnegative integer" >&2
    exit 2
fi
umask 077
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/parent" "$work/candidate"
# Export complete tracked compiler inputs. Both revisions use their own library,
# and neither can see the working tree's uncommitted compiler sources.
git archive "$parent" src library | tar -xf - -C "$work/parent"
git archive "$candidate" src library | tar -xf - -C "$work/candidate"
for side in parent candidate; do
    "$compiler" ir src/main.vva --source-dir "$work/$side" \
        --library-dir "$work/$side/library" --no-store -o "$work/$side.vvair"
done
"$compiler" certificate "$work/candidate.vvair" --against "$work/parent.vvair" \
    --limit "$limit" --format "$format" --no-store
