#!/usr/bin/env bash
# Compare the kernel's loan candidates with a scan of every stored loan.
#
# The gate runs the default mode (suite loan-index-scan). Run the controls
# separately. Each invocation builds once from the stored seed.
#
#     bash tools/loan-index-scan-test.sh
#     bash tools/loan-index-scan-test.sh --control carrier-kind
#     bash tools/loan-index-scan-test.sh --control carrier-kind-no-scan
#     bash tools/loan-index-scan-test.sh --control no-crossed
#
# The root filter in formal/referent-cut assumes the index reflects the loans;
# formal/ReferentCutIndex.lean proves the updates keep it so. This checks the
# unions at exercised queries only. One bucket can mask another. The scan
# trusts Loans.values, resolution and view_owner. The original ordered loops
# still apply activity, projection and permission checks and issue errors.
set -eu -o pipefail

control=
case "${1-}" in
    '') ;;
    --control)
        control=${2-}
        case "$control" in
            carrier-kind | carrier-kind-no-scan | no-crossed) ;;
            *) echo "usage: $0 [--control carrier-kind|carrier-kind-no-scan|no-crossed]" >&2; exit 2 ;;
        esac ;;
    *) echo "usage: $0 [--control carrier-kind|carrier-kind-no-scan|no-crossed]" >&2; exit 2 ;;
esac

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
kernel=src/check/kernel.vva
cases=tests/conformance/loan_ancestry
retained=$cases/origin_parameter_retained_crossed.vva
released=$cases/origin_parameter_released_crossed.vva
zombie=$cases/zombie_read.vva

mkdir -p target
work=$(mktemp -d "$root/target/loan-index-scan.XXXXXX")
trap 'rm -rf "$work"' EXIT

cp -R src library "$work/"
# Every edit names one exact text and fails on drift.
CONTROL=$control perl -0777 -e '
use strict; use warnings;
my $control = $ENV{CONTROL};
my $text = do { local $/; <> };
sub once {
    my ($needle, $replacement) = @_;
    my $count = () = $text =~ /\Q$needle\E/g;
    die "kernel drift at \"$needle\"\n" unless $count == 1;
    my $at = index($text, $needle);
    substr($text, $at, length($needle)) = $replacement;
}
# A crossed storage shares the root of its path source. Include it explicitly
# so the scan does not depend on source_origins keeping that root.
my $scan = <<'"'"'EOS'"'"';
fn scan_candidates(
    loans: &Loans, sources: &[SourceBound], parents: &[Parent],
    crossed: &[(SourceBound, SourceBound)], write: bool, view_owner: bool,
) -> BTreeSet<Place> {
    let mut roots = Vec::new();
    for source in sources { roots.push(source.origin.root.clone()); }
    for parent in parents {
        if parent.retired.is_none() { roots.push(Root::Local(parent.holder.local)); }
    }
    for (_, storage) in crossed { roots.push(storage.origin.root.clone()); }
    let mut expected = BTreeSet::new();
    for (holder, item) in &loans.values {
        if (write || item.mutable) && item.sources.iter().any(|s| roots.contains(&s.origin.root)) {
            expected.insert(holder.clone());
        }
        for link in &item.parents {
            if let Some(old) = &link.retired {
                if (write || old.mutable) && old.sources.iter().any(|s| roots.contains(&s.origin.root)) {
                    expected.insert(holder.clone());
                }
            } else if write && view_owner && sources.iter().any(|s| s.origin.root == Root::Local(link.holder.local)) {
                expected.insert(holder.clone());
            }
        }
    }
    expected
}
EOS
# A trap names the compiler line, not the input. Give the two reads distinct
# assertion sites so an earlier mismatch or an unrelated trap fails the control.
my $read_sites = <<'"'"'EOS'"'"';
    if !write && scanned.len() == candidates.len() + 1 {
        if state.site == Some((13, 13)) && !resolved.crossed.is_empty() {
            assert!(candidates == scanned); // retained_crossed
        }
        if state.site == Some((9, 13)) {
            assert!(candidates == scanned); // zombie_read
        }
    }
EOS
my $other = <<'"'"'EOS'"'"';
    let no_parents: Vec<Parent> = Vec::new();
    let no_crossings: Vec<(SourceBound, SourceBound)> = Vec::new();
    let scanned = scan_candidates(&state.loans, &loan.sources, &no_parents, &no_crossings, mutable, false);
EOS
my $loan = <<'"'"'EOS'"'"';
    let scanned = scan_candidates(&state.loans, &resolved.sources, &parents,
                                  &resolved.crossed, write, view_owner);
EOS
if ($control eq "carrier-kind" || $control eq "carrier-kind-no-scan") {
    once("self.index_sources(&holder, &old.sources, old.mutable);",
         "self.index_sources(&holder, &old.sources, loan.mutable);");
}
if ($control ne "carrier-kind-no-scan") {
    if ($control eq "no-crossed") {
        once("            || crossed_conflicts(loan, &parents, &resolved.crossed, write)\n", "");
    }
    once("fn loan_use(", "\n" . $scan . "fn loan_use(");
    $loan .= "\n" . $read_sites if $control eq "carrier-kind";
    for my $pair (["other", $other], ["loan", $loan]) {
        my ($var, $check) = @$pair;
        my $anchor = "    for holder in candidates {\n        let $var = state.loans.get(&holder).unwrap();";
        once($anchor, $check . "    assert!(candidates == scanned);\n" . $anchor);
    }
}
print $text;
' "$work/$kernel" >"$work/kernel.instrumented"
mv "$work/kernel.instrumented" "$work/$kernel"

gzip -dc seed/velvalia.gz >"$work/seed"
chmod 700 "$work/seed"
compiler=$work/probe
(cd "$work" && ./seed build src/main.vva --runtime-source library/runtime.vva \
    --inline-limit 64 --no-store -o "$compiler")

# Run the compiler and require this exact status, an empty stdout and this stderr.
expect() {
    local status=$1 error=$2 got=0
    shift 2
    "$compiler" "$@" --library-dir library --no-store >"$work/out" 2>"$work/err" || got=$?
    if [ -n "$error" ]; then printf '%s\n' "$error" >"$work/want"; else : >"$work/want"; fi
    if [ "$got" -ne "$status" ] || [ -s "$work/out" ] || ! cmp -s "$work/want" "$work/err"; then
        printf 'expected status %s and stderr %q, got status %s, stdout %q, stderr %q\n' \
            "$status" "$error" "$got" "$(cat "$work/out")" "$(cat "$work/err")" >&2
        exit 1
    fi
}

if [ -z "$control" ]; then
    bash tools/origin-rule-test.sh "$compiler"
    for source in "$zombie" "$cases/shared_siblings.vva"; do
        "$compiler" test "$source" --library-dir library --no-store
    done
    echo "ok loan index agrees with the scan"
    exit 0
fi

expect 0 '' check "$released"
echo "ok $control accepted ${released##*/}"
if [ "$control" = carrier-kind ]; then
    for pair in "$retained:retained_crossed" "$zombie:zombie_read"; do
        case=${pair%%:*} marker=${pair##*:}
        site=$(grep -n -F -x "            assert!(candidates == scanned); // $marker" "$work/$kernel" | cut -d: -f1)
        error="$kernel:$site: R0005 assertion failed"
        expect 1 "$error" check "$case"
        echo "ok $control caught on ${case##*/} at $error"
    done
else
    # The crossed test runs after candidate selection. Only a verdict
    # comparison can catch its removal, even when the sets agree.
    expect 0 '' check "$retained"
    error="FAIL $retained interpreter: expected E_BORROW, checker accepted
E_TEST $retained: 1 failures, 0 passed, 0 pending"
    expect 1 "$error" test "$retained" --engine interpreter
    echo "ok $control caught by conformance on ${retained##*/}: expected E_BORROW, checker accepted"
fi
