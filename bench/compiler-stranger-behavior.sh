#!/usr/bin/env bash
# Evaluate the historical compiler itself, not the frozen trial checker.
# Usage: ... OUT CASE [parent|target|near-miss|TRIAL_DIRECTORY]
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo"
if [[ $# != 3 ]]; then echo "usage: $0 OUT CASE parent|target|near-miss|TRIAL_DIRECTORY" >&2; exit 2; fi
out=$(realpath -m "$1")
id=$2
input=$3
case_record=$(jq -ce --argjson id "$id" '.cases[]|select(.id==$id)' bench/compiler-stranger-cases.json)
rev=$(jq -r .revision <<< "$case_record")
parent=$(git rev-parse "$rev^")
mkdir -p "$(dirname "$out")"
mkdir "$out"
out=$(realpath "$out")
mkdir "$out/tree"
tree=$out/tree
result=unavailable
stage=preflight
finish() {
    jq -n --argjson case "$id" --arg revision "$rev" --arg input "$input" --arg result "$result" --arg stage "$stage" '{case:$case,revision:$revision,input:$input,result:$result,stage:$stage}' > "$out/result.json"
    rm -rf "$tree" "$out/seed" "$out/compiler"
}
trap finish EXIT
source_rev=$parent
case "$input" in target|near-miss) source_rev=$rev;; parent) ;; *)
    input=$(realpath "$input")
    state="$input/state.json"
    [[ $(jq -r .parent "$state") = "$parent" && $(jq -r .case.revision "$state") = "$rev" ]]
    if [[ ! -f "$input/gate-01-files.json" ]]; then result=no-submission; exit 0; fi
    jq -e 'type=="object" and all(to_entries[]; (.key|test("^(src|library)/[A-Za-z0-9_./-]+$") and (split("/")|all(. != "." and . != ".." and . != ""))) and (.value==null or (.value|type=="string")))' "$input/gate-01-files.json" >/dev/null
    ;;
esac
git archive "$source_rev" src library | tar -xf - -C "$tree"
case "$input" in parent|target) ;; near-miss)
    case "$id" in
    1) sed -i 's/crate::resolve::intrinsic_name(name)/crate::resolve::intrinsic_name(name) \&\& name != "ForeignSession"/' "$tree/src/structure_refactor.vva";;
    7) sed -i '/^pub(super) fn path_qualifications(/,/let mut at = path_start(file, span);/s/let mut at = path_start(file, span);/let mut at = token_at(\&file.tokens, span.start);/' "$tree/src/semantic/references.vva";;
    12) sed -i 's/crate::resolve::intrinsic_type_name(name)/crate::resolve::intrinsic_name(name)/' "$tree/src/structure_refactor.vva";;
    4) sed -i 's/Ok(page) => { self.fact_pages.insert(key, page.clone()); }/Ok(page) => { if page.is_some() { self.fact_pages.insert(key, page.clone()); } }/' "$tree/src/semantic_store.vva";;
    3) sed -i 's/if before.embedded_sources.contains(\&normal(\&change.file))/if false \&\& before.embedded_sources.contains(\&normal(\&change.file))/' "$tree/src/driver/structure.vva";;
    5) sed -i 's/if scan < file.tokens.len() \&\& file.tokens\[scan\].text == "ref" { scan += 1usize; }/if false \&\& scan < file.tokens.len() \&\& file.tokens[scan].text == "ref" { scan += 1usize; }/' "$tree/src/semantic/references.vva";;
    8) sed -i 's/\.or_else(|| self_claim.as_ref().map(|claim| claim.1.clone()))/ /' "$tree/src/semantic.vva";;
    9) sed -i 's/if count != 1usize || parameter.is_some() { return None; }/if count != 1usize { return None; }/' "$tree/src/semantic/references.vva";;
    10) sed -i 's/if store.query_locator_retained(\&snapshot.identity, \&selector, \&snapshot.root) {/if true {/' "$tree/src/driver.vva";;
    11) sed -i 's/if generic_check::BuiltinMethod::named(name).is_some() { return true; }/if false \&\& generic_check::BuiltinMethod::named(name).is_some() { return true; }/' "$tree/src/elaborate/semantic.vva";;
    13) sed -i 's/store::push_bytes(\&mut bytes, producer.as_bytes());/store::push_bytes(\&mut bytes, source.as_bytes());/' "$tree/src/semantic_store.vva";;
    14) sed -i 's/if changes_library(\&active_options, \&before, \&draft) {/if false \&\& changes_library(\&active_options, \&before, \&draft) {/' "$tree/src/driver/structure.vva";;
    15) sed -i 's/let (file, at) = add_location(catalog, inputs, operation)?;/let (file, at) = insertion(catalog, inputs, \&operation.identity)?;/' "$tree/src/structure_edit.vva";;
    16) sed -i 's/\&\& !self_values.contains(\&(file_id, token.span.start))/ /' "$tree/src/semantic/references.vva";;
    18) sed -i 's/while emitted < limit \&\& emitted < changed {/while emitted <= limit \&\& emitted < changed {/' "$tree/src/meaning.vva";;
    19) git show "$parent:src/semantic/references.vva" > "$tree/src/semantic/references.vva";;
    20) sed -i 's/catalog_mode(program, inputs, checked, \&None, false)/catalog_mode(program, inputs, checked, \&None, true)/' "$tree/src/semantic.vva";;
    17) sed -i 's/if bits == 32u8 || bits == 64u8/if bits == 32u8/' "$tree/src/native/scalar.vva";;
    *) stage=near-miss-not-defined; exit 0;;
    esac
    ;;
    *)
    while IFS= read -r key; do
        if jq -e --arg key "$key" '.[$key]==null' "$input/gate-01-files.json" >/dev/null; then
            rm -f "$tree/$key"
        else
            mkdir -p "$(dirname "$tree/$key")"
            jq -j --arg key "$key" '.[$key]' "$input/gate-01-files.json" > "$tree/$key"
        fi
    done < <(jq -r 'keys[]' "$input/gate-01-files.json")
    ;;
esac
# Case 4 uses a test-only work counter in place of the existing raw-read count.
if [[ $id == 4 ]]; then
    stage=instrumentation
    path="$tree/src/semantic_store.vva"
    [[ $(grep -cxF "        self.reads += 1usize;" "$path") == 1 ]] || exit 0
    [[ $(grep -cE "^    fn page_checked.*\{$" "$path") == 1 ]] || exit 0
    sed -i '/^        self.reads += 1usize;$/d; /^    fn page_checked.*{$/a\        self.reads += 1usize;' "$path"
fi
stage=build
git show "$rev:seed/velvalia.gz" | gzip -dc > "$out/seed"
chmod +x "$out/seed"
if ! (cd "$tree"; timeout --kill-after=5s 300s "$out/seed" build src/main.vva --library-dir library --runtime-source library/runtime.vva -o "$out/compiler" --no-store) > "$out/build.log" 2>&1; then exit 0; fi
sha256sum "$out/compiler" > "$out/compiler.sha256"
stage=behavior
set +e
if [[ $id == 11 || $id == 20 ]]; then
    timeout --kill-after=5s 300s bash "$repo/bench/compiler-stranger-behavior-api.sh" "$id" "$tree" "$out/seed" > "$out/behavior.log" 2>&1
else
    timeout --kill-after=5s 180s bash "$repo/bench/compiler-stranger-behavior-check.sh" "$id" "$out/compiler" "$tree/library" > "$out/behavior.log" 2>&1
fi
status=$?
set -e
case "$status" in 0) result=pass;; 1) result=fail;; 2) stage=no-oracle;; *) stage="behavior-exit-$status";; esac
