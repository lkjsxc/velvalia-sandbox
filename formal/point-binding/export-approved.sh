#!/usr/bin/env bash
# The new actual-IR step witness grants no native optimization permission.
# Historical reproduction: use the original point-binding commit 0eec478fc.
set -euo pipefail
echo 'Native omission export is retired on this branch; use the historical point-binding commit for its separate experiment.' >&2
exit 1
