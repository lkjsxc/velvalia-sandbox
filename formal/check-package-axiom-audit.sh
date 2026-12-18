#!/bin/sh
# Shell-only regression controls for the package proof's axiom-output audit.
set -eu
cd "$(dirname "$0")/.."
fixtures=formal/fixtures/package-axiom-audit
mkdir -p target
tmp=$(mktemp -d "$PWD/target/package-axiom-audit.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
accept() { awk -f formal/check-axiom-log.awk "$1"; }
refuse() {
    audit_status=0
    awk -f formal/check-axiom-log.awk "$1" > "$tmp/refusal" 2>&1 || audit_status=$?
    if [ "$audit_status" -ne 1 ]; then
        echo "expected axiom audit refusal for $1, got $audit_status" >&2
        cat "$tmp/refusal" >&2
        exit 1
    fi
    grep -F "$2" "$tmp/refusal" >/dev/null
}
accept "$fixtures/allowed-wrapped.txt"
: > "$tmp/empty"
accept "$tmp/empty"
printf "'wrapped_header' depends\n on axioms:\n [propext,\n Quot.sound]\n" > "$tmp/header"
accept "$tmp/header"
refuse "$fixtures/forbidden-wrapped.txt" 'forbidden axiom name in log'
refuse "$fixtures/unknown-wrapped.txt" 'unlisted axiom: Review.unlistedAxiom'
refuse "$fixtures/unterminated.txt" 'unterminated axiom list'
for axiom in Classical.choice ofReduceBool Lean.ofReduceBool sorryAx trustCompiler; do
    cat "$fixtures/allowed-wrapped.txt" > "$tmp/outside"
    printf '\nother output: %s\n' "$axiom" >> "$tmp/outside"
    refuse "$tmp/outside" 'forbidden axiom name in log'
done
printf "'empty_entry' depends on axioms: [propext,, Quot.sound]\n" > "$tmp/malformed"
refuse "$tmp/malformed" 'unlisted axiom:'
printf "'missing_comma' depends on axioms: [propext Quot.sound]\n" > "$tmp/malformed"
refuse "$tmp/malformed" 'unlisted axiom:'
printf "'missing_open' depends on axioms: propext, Quot.sound]\n" > "$tmp/malformed"
refuse "$tmp/malformed" 'missing axiom list'
echo 'ok package axiom audit: wrapped lists, complete allowlist, forbidden names and malformed output'
