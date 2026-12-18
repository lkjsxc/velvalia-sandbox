#!/bin/sh
# A dependency-only mutation exercises the actual fast inventory and staging
# paths without running any compiler or changing the checked-in source tree.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
mkdir -p "$work/tools" "$work/src/check" "$work/src/leaf" "$work/fixtures" "$work/copied" "$work/library" "$work/src/backend"
cp tools/harness-closure.sh tools/harness-closure.awk "$work/tools/"
cd "$work"
cat >src/main.vva <<'SOURCE'
pub mod check; pub mod interpreter; pub mod dependency; pub mod leaf;
pub mod absolute; pub mod backend;
pub mod decoy;
SOURCE
cat >src/check.vva <<'SOURCE'
mod nested;
use crate /* comment /* nested */ */ ::
    {dependency as d};
const TEXT: &str = "crate::decoy; mod decoy;";
const ABSOLUTE: [usize; 1] = [::absolute::VALUE];
const RAW: &str = r##"
mod decoy;
crate::decoy
"##;
SOURCE
cat >src/check/nested.vva <<'SOURCE'
use super::super::{leaf};
SOURCE
printf '%s\n' 'use crate::leaf;' >src/dependency.vva
printf '%s\n' 'pub const VALUE: usize = 42usize;' >library/absolute.vva
ln -s ../library/absolute.vva src/absolute.vva
printf '%s\n' 'mod value;' >src/leaf/mod.vva
printf '%s\n' 'pub fn answer() -> usize { 42usize }' >src/leaf/value.vva
printf '%s\n' 'pub fn answer() -> usize { 0usize }' >src/decoy.vva
printf '%s\n' 'pub fn run() {}' >src/interpreter.vva
printf '%s\n' 'mod check; fn main() {}' >src/checker_first.vva
printf '%s\n' 'mod check; mod interpreter; fn main() {}' >src/checker_second.vva
printf '%s\n' 'mod interpreter; fn main() {}' >src/model_only.vva
printf '%s\n' 'mod check; mod local; fn main() {}' >fixtures/main.vva
printf '%s\n' 'pub fn local() {}' >fixtures/local.vva

status=0
sh tools/harness-closure.sh >out 2>error || status=$?
[ "$status" -eq 1 ]
for root in checker_first checker_second; do
    grep -Fq "src/$root.vva: missing compiler module dependency" error
    grep -Fq "src/$root.vva: missing compiler module leaf" error
    grep -Fq "src/$root.vva: missing compiler module absolute" error
done
if grep -Eq 'model_only|decoy' error; then cat error >&2; exit 1; fi
sh tools/harness-closure.sh fixtures/main.vva copied
for module in dependency leaf absolute; do grep -Fxq "mod $module;" copied/main.vva; done
for module in check.vva check/nested.vva dependency.vva leaf/mod.vva leaf/value.vva absolute.vva; do
    cmp "src/$module" "copied/$module"
done
cmp fixtures/local.vva copied/local.vva
[ ! -L copied/absolute.vva ]
[ ! -e copied/decoy.vva ]
[ ! -e copied/interpreter.vva ]
for root in checker_first checker_second; do
    printf '%s\n' 'mod dependency; mod leaf; mod absolute;' >>"src/$root.vva"
done
sh tools/harness-closure.sh
printf '%s\n' 'mod layout;' >src/backend.vva
printf '%s\n' 'use super::*;' >src/backend/layout.vva
printf '%s\n' 'mod relocated; fn main() {}' >fixtures/mounted.vva
printf '%s\n' 'mod layout;' >fixtures/relocated.vva
mkdir flat nested
status=0
sh tools/harness-closure.sh fixtures/mounted.vva flat main.vva relocated=backend/layout >out 2>error || status=$?
[ "$status" -eq 1 ]
grep -Fq "root glob in src/backend/layout.vva" error
sh tools/harness-closure.sh fixtures/mounted.vva nested main.vva relocated/layout=backend/layout
cmp src/backend/layout.vva nested/relocated/layout.vva
printf '%s\n' 'ok harness closure: direct roots, grouped/relative imports, transitive copies, literal/comment exclusion'
