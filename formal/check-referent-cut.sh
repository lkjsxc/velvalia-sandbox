#!/bin/sh
# LEAN=/absolute/path/to/lean-4.19.0/bin/lean sh formal/check-referent-cut.sh
#
# The cut of a stored shared reference (docs/ir.md, "A `&T` stored behind a
# parameter"): the kernel text the model transcribes, the Lean proofs, their
# source policy and their dependencies. Lean elaboration only; no compiler.
set -eu
umask 077
unset LEAN_PATH LEAN_SRC_PATH LEAN_SYSROOT
export LEAN

refuse() {
    printf 'Referent cut: %s\n' "$1" >&2
    exit 1
}

case ${LEAN:-} in
    /*) ;;
    *) refuse 'set LEAN to the absolute path of Lean 4.19.0' ;;
esac
[ "$("$LEAN" --short-version)" = 4.19.0 ] || refuse 'expected Lean 4.19.0'
here=$(CDPATH= cd "$(dirname "$0")" && pwd -P)
root=$(CDPATH= cd "$here/.." && pwd -P)
mkdir -p "$root/target"
out=$(mktemp -d "$root/target/referent-cut.XXXXXXXX")
trap 'rm -rf "$out"' 0
trap 'exit 1' HUP INT TERM
cd "$out"
mkdir src deps
modules='ReferentCut ReferentCutGhost ReferentCutSound ReferentCutLinks ReferentCutJoins
    ReferentCutRecorded ReferentCutIndex ReferentCutValues ReferentCutControls'
for module in $modules; do cp "$here/$module.lean" src/; done

# The kernel functions the model transcribes, as text. A
# change to one of them fails here: transcribe it again, or retire the proof.
function_text() {
    awk -v name="$2" '
        index($0, "fn " name "(") == 1 || index($0, "fn " name "<") == 1 ||
            index($0, "pub(crate) fn " name "(") == 1 { on = 1 }
        on { print }
        on && /^}/ { exit }
    ' "$1"
}
# A method by its name. Each name used here belongs to one method.
method_text() {
    awk -v name="$2" '
        index($0, "    fn " name "(") == 1 { on = 1 }
        on { print }
        on && /^    }/ { exit }
    ' "$1"
}
kernel=$root/src/check/kernel.vva
scalar=$root/src/facts/scalar.vva
facts=$root/src/facts.vva
functions='is_prefix overlaps holds_reference overlaps_bound conflicts conflicts_at
    crossed_conflicts name_cut check_external_write bound_covers covered_retired
    prune_covered unexcused inherit_parent retire_parent extend_bounds drop_parent
    overlaps_sources copies_reference resolve_shared_borrow join_parents join_parent
    split_proven exclusive_bounds vacuous_parents normalize_sources same_set
    widen_exact loan_active finish_path resolve_place shared_reference
    disjoint_partitions source_origins dedup_adjacent get_or_default remove_index within'
methods='live same_loan covers along push remove_place index_sources for_target
    remove unindex_sources get extend for_holder descendants'
{
    for name in $functions; do function_text "$kernel" "$name"; done
    function_text "$scalar" path_overlaps
} >modeled.vva
[ "$(grep -c '^}' modeled.vva)" -eq 39 ] || refuse 'a modeled kernel function is missing'
# `overlaps` in the kernel calls the method of `Origin`, which is `Storage`:
# the root comparison is there, and `path_overlaps` alone does not have it.
# The method is taken inside `impl Storage`; `Term` has one of the same name.
grep -Fxq 'use crate::facts::scalar::{path_overlaps, Root, Storage as Origin};' "$kernel" ||
    refuse 'Origin is no longer Storage'
awk '
    $0 == "impl Storage {" { storage = 1 }
    storage && index($0, "    pub(crate) fn overlaps(") == 1 { found++; on = 1 }
    on { print }
    on && /^    }/ { on = 0; ends++ }
    /^}/ { storage = 0 }
    END { if (found != 1 || ends != 1) exit 1 }
' "$scalar" >storage.vva || refuse 'expected one Storage::overlaps'
# `live` and `maybe_live` are `Facts`, a bit for each local. The model lists
# the locals whose bit is set: a new set is empty, `at` is membership, `set`
# adds or removes one local, and `intersection` and `union` are those of the
# two sets. These are the methods the liveness lines call. `resize` is
# among them because the model reads it as doing nothing: the two sets of a
# join have one length.
bits='new get at set resize combined intersection union'
facts_text() {
    awk -v name="$1" '
        $0 == "impl Facts {" { inside = 1 }
        inside && (index($0, "    pub(crate) fn " name "(") == 1 ||
            index($0, "    fn " name "(") == 1) { found++; on = 1 }
        on { print }
        on && /^    }/ { on = 0; ends++ }
        /^}/ { inside = 0 }
        END { if (found != 1 || ends != 1) exit 1 }
    ' "$facts"
}
for name in $bits; do
    facts_text "$name" || refuse "expected one Facts::$name"
done >facts.vva
# Four methods of Parent and ten of Loans. Pin both directions of
# root maintenance and the value lookup used by the candidate scan.
for name in $methods; do method_text "$kernel" "$name"; done >methods.vva
[ "$(grep -c '^    }' methods.vva)" -eq 14 ] || refuse 'a modeled method is missing'
[ "$(grep -c '^    fn ' methods.vva)" -eq 14 ] || refuse 'a modeled method is not alone'
for name in $methods; do
    [ "$(grep -c "^    fn $name(" "$kernel")" -eq 1 ] || refuse "more than one method named $name"
done
# Blocks inside a function, from the first line that contains START to the
# next line that contains END: one step of `walk_origin` through a holder
# with the path it leaves pending for each source of the loan, the end of a
# path, the pending paths with the order the walk takes them in, what the
# walk returns once no path is pending, the holder a path steps through
# with the test that sends only a stored copy past that step, the
# candidates of `access` from the root index, the conflict test of `access`
# against one loan, the loan a parameter holds at entry,
# `Op::Borrow` with its two tests and the loan it records, and both passes of
# `merge` over the incoming loans. Four are the liveness the model
# keeps: no local is live or possibly live before the parameters are set,
# a parameter is both at entry, `put` refuses a destination that is
# possibly live and makes it both, and `forget` clears both and ends the
# loans of the local. The equality of loans that `validate_merge` asks is
# the whole `impl`.
block_text() {
    function_text "$kernel" "$1" | awk -v start="$2" -v end="$3" '
        !on && index($0, start) { on = 1 }
        on { print }
        on && index($0, end) { done = 1; exit }
        END { if (!done) print "unterminated block" }
    '
}
{
    block_text walk_origin 'let mut visited = visited;' \
        'pending.push((next, path, effects.clone(), rest));'
    block_text walk_origin 'let mut source = source;' \
        'finish_path(&mut sources, &mut parents, source, path);'
    block_text walk_origin 'let mut pending = vec![(' \
        'while let Some((source, visited, mut effects, mut copied)) = pending.pop() {'
    block_text walk_origin 'normalize_sources(&mut sources);' '}, uncopied)'
    block_text walk_origin 'let mut found = None;' \
        'if stored && !loan.mutable && index + 1 == length && copied.written > 0 {'
    block_text access 'let mut candidates: BTreeSet<Place> = BTreeSet::new();' \
        'for holder in candidates {'
    block_text access 'for holder in candidates {' \
        '|| crossed_conflicts(loan, &parents, &resolved.crossed, write)'
    block_text check_function_body 'for (path, mutable) in reference_paths(types, function.locals[i].ty) {' \
        'let input_regions = scoped::InputRegions::new('
    block_text check_function_body 'Op::Borrow {' '});'
    block_text merge 'let mut absent: Vec<Place> = Vec::new();' \
        'a.absent_references.extend_from_slice(&b.absent_references);'
    block_text check_function_body 'let mut state = State {' \
        'maybe_live: Facts::new(function.locals.len()),'
    block_text check_function_body 'for i in 0..function.params {' 'state.maybe_live.set(i, true);'
    block_text put 'if state.maybe_live.at(local) {' 'state.maybe_live.set(local, true);'
    block_text forget 'state.live.set(local, false);' \
        'remove_provenance(state, &Place::local(local));'
    awk '
        $0 == "impl PartialEq for Loan {" { on = 1 }
        on { print }
        on && /^}/ { done = 1; exit }
        END { if (!done) print "unterminated block" }
    ' "$kernel"
} >blocks.vva
sha256sum -c >/dev/null <<'PIN' || refuse 'a modeled kernel function changed'
42e9f076670a7d206dd4829f4c7e6c29dff44afc8a28b161d8af9e1cdbd4c436  modeled.vva
e2e2cd9809748043fbdc3e99496e190c32949c88aa54bb2e0b6f469401530699  storage.vva
d07643964a115ee8518563ed591fcbcad3b6840df8f7b9dab2d25c1c05468196  methods.vva
3453bf17e96f24d2baf99febf0201c06eb2d2ee04589c9823c51d64dea147bfb  facts.vva
0681229ec5512f210416214520c96f0a5cce7d561049f44ca678c8c6b4a54031  blocks.vva
PIN
# The other places the model relies on, each inside its function: the
# sources of `access` and the roots it takes its candidates for, and that
# the loans of a local end through
# `remove_place`. A backedge is accepted where the loans of the loop entry
# equal the loans it brings. A local is live after a join only where both
# paths left it live, and it is possibly live where either did. `access`
# refuses a place whose local is not live; the exception is for a whole
# local in the two cleanup modes, and a borrow reads in mode 0. So a holder
# with a loan on one path only is not read and not borrowed through after
# the join, and `put` takes it as no destination until it ended.
bound() {
    "$1" "$kernel" "$2" | grep -Fq -- "$3" || refuse "$2 no longer has: $3"
}
bound function_text check_function_body 'loans: Loans::default(),'
bound function_text access 'let resolved = resolve_place(state, types, function, place);'
bound function_text access 'let targets = source_origins(&resolved.sources);'
bound function_text remove_provenance 'state.loans.remove_place(place);'
bound function_text validate_merge \
    'if a.loans != b.loans || !same_set(&a.absent_references, &b.absent_references) {'
bound function_text merge 'a.live = a.live.intersection(&b.live);'
bound function_text merge 'a.maybe_live = a.maybe_live.union(&b.maybe_live);'
bound function_text access \
    'let optional_root = (mode == 2 || mode == 3) && place.projections.is_empty();'
bound function_text access 'if !state.live.at(place.local) && !optional_root {'
# Map equality asks `Loan::eq` of the entry loan against the backedge's.
grep -Fq 'if ak != bk || av != bv {' "$root/library/ordered_map.vva" ||
    refuse 'the equality of ordered maps changed'
# The loans are a map by holder: one loan for a holder. The root index is two
# maps from a root to a set of holders.
awk '
    $0 == "struct Loans {" { on = 1 }
    on && $0 == "    values: BTreeMap<Place, Loan>," { found = 1 }
    on && /^}/ { exit }
    END { if (!found) exit 1 }
' "$kernel" || refuse 'the loans are no longer a map by holder'
awk '
    $0 == "struct Loans {" { on = 1 }
    on && $0 == "    targets: BTreeMap<Root, BTreeSet<Place>>," { targets = 1 }
    on && $0 == "    mutable_targets: BTreeMap<Root, BTreeSet<Place>>," { mutable = 1 }
    on && /^}/ { exit }
    END { if (!targets || !mutable) exit 1 }
' "$kernel" || refuse 'the root index is no longer a set of holders for a root'

# Every kernel function the model or its README names in backticks is on one
# of these lists: pinned whole above, bound in part (a block or a line),
# named as outside the model, or a word of the text that a method of some
# other type happens to share. A name on none of them fails here. Of the
# methods of `Facts`, `new` and `set` are left off as other methods share
# those names. Only Loans::get and Facts::get are pinned for `get`.
whole="$functions path_overlaps $methods eq at resize combined intersection union"
partly='access check_function_body merge put forget validate_merge walk_origin'
outside='carried_provenance rebase_parents loan_use resolve_copied_reference resolve_origin'
words='exact storage value'
for module in $modules; do cat "src/$module.lean"; done | cat - "$here/referent-cut/README.md" |
    grep -o '`[^`]*`' | tr -d '`' | grep -E '^([A-Za-z]+::)?[a-z_][a-z0-9_]*$' |
    sed 's/^.*:://' | sort -u >named
[ -s named ] || refuse 'the model names no kernel function'
while read -r name; do
    grep -Eq "^(    )?(pub\(crate\) )?fn $name[(<]" "$kernel" "$scalar" "$facts" || continue
    case " $(echo $whole $partly $outside $words) " in
        *" $name "*) ;;
        *) refuse "the model names the kernel function $name, which the runner does not list" ;;
    esac
done <named

# Source policy and escape scan.
{
    printf '%s\n' "$out/src/ReferentCut.lean"
    printf '%s %s\n' "$out/src/ReferentCutGhost.lean" ReferentCut
    printf '%s %s\n' "$out/src/ReferentCutSound.lean" ReferentCutGhost
    printf '%s %s\n' "$out/src/ReferentCutLinks.lean" ReferentCutSound
    printf '%s %s\n' "$out/src/ReferentCutJoins.lean" ReferentCutLinks
    printf '%s %s\n' "$out/src/ReferentCutRecorded.lean" ReferentCutJoins
    printf '%s %s\n' "$out/src/ReferentCutIndex.lean" ReferentCutRecorded
    printf '%s %s\n' "$out/src/ReferentCutValues.lean" ReferentCutIndex
    printf '%s %s\n' "$out/src/ReferentCutControls.lean" ReferentCutValues
} >manifest
"$LEAN" -j1 -DwarningAsError=true --run "$here/ProofSourcePolicy.lean" "$out/manifest"
for module in $modules; do
    awk -f "$here/ancestry-join/scan-escapes.awk" "src/$module.lean" || refuse "escape scan: $module"
done

# Build. A module that prints anything fails.
export LEAN_PATH="$out/deps"
for module in $modules; do
    "$LEAN" -j1 --root=src -DwarningAsError=true -o "deps/$module.olean" "src/$module.lean" \
        >"$module.log" 2>&1 || { cat "$module.log" >&2; refuse "build: $module"; }
    [ ! -s "$module.log" ] || { cat "$module.log" >&2; refuse "$module printed output"; }
done

# Dependencies of every named result: within propext and Quot.sound.
echo ReferentCutControls >audit.imports
cat >audit.names <<'NAMES'
Vva.ReferentCut.holdsReference_storage
Vva.ReferentCut.resolvePlace_wellCut
Vva.ReferentCut.storage_name_unique
Vva.ReferentCut.cut_separation
Vva.ReferentCut.boundCovers_sound
Vva.ReferentCut.covers_permits
Vva.ReferentCut.covers_permits_storage
Vva.ReferentCut.coveredRetired_inside
Vva.ReferentCut.joined_from
Vva.ReferentCut.gathered_from
Vva.ReferentCut.stepped_from
Vva.ReferentCut.copied_from
Vva.ReferentCut.stepped_link_sound
Vva.ReferentCut.copied_link_sound
Vva.ReferentCut.endName_wellCut
Vva.ReferentCut.boundCovers_trans
Vva.ReferentCut.boundCovers_overlaps
Vva.ReferentCut.covers_of_covered
Vva.ReferentCut.joinProven_covers
Vva.ReferentCut.alternative_covers
Vva.ReferentCut.joinParent_covers_left
Vva.ReferentCut.joinParent_covers_right
Vva.ReferentCut.joinParents_covers_left
Vva.ReferentCut.joinParents_covers_right
Vva.ReferentCut.walkPaths_sources
Vva.ReferentCut.walkPaths_ends
Vva.ReferentCut.walkPaths_crossed
Vva.ReferentCut.ended_from
Vva.ReferentCut.walkPaths_from
Vva.ReferentCut.resolvePlace_single
Vva.ReferentCut.resolveSharedBorrow_single
Vva.ReferentCut.resolveSharedBorrow_sources
Vva.ReferentCut.resolvePlace_source
Vva.ReferentCut.sourced_single
Vva.ReferentCut.place_link_sound
Vva.ReferentCut.shared_link_sound
Vva.ReferentCut.place_source
Vva.ReferentCut.live_excuse_sound
Vva.ReferentCut.retired_excuse_sound
Vva.ReferentCut.touched_name_checked
Vva.ReferentCut.refused_of_clash
Vva.ReferentCut.own_refused_or_excused
Vva.ReferentCut.retired_refused_or_excused
Vva.ReferentCut.referent_access_untouched
Vva.ReferentCut.admitted_access_untouched
Vva.ReferentCut.admitted_write_unread
Vva.ReferentCut.retired_access_untouched
Vva.ReferentCut.retired_write_unread
Vva.ReferentCut.covered_access_untouched
Vva.ReferentCut.covered_write_unread
Vva.ReferentCut.pruned_access_untouched
Vva.ReferentCut.pruned_write_unread
Vva.ReferentCut.unlinked_access_untouched
Vva.ReferentCut.unlinked_write_unread
Vva.ReferentCut.external_write_same
Vva.ReferentCut.body_stable
Vva.ReferentCut.names_at_entry
Vva.ReferentCut.body_access_untouched
Vva.ReferentCut.borrowLoan_links
Vva.ReferentCut.borrow_linkSound
Vva.ReferentCut.borrow_frame
Vva.ReferentCut.endChild_links
Vva.ReferentCut.outlive_linkSound
Vva.ReferentCut.loanSound_iff
Vva.ReferentCut.loanSound_of_links
Vva.ReferentCut.loanSound_joined
Vva.ReferentCut.denotes_storage
Vva.ReferentCut.covers_permits_cell
Vva.ReferentCut.denoting_overlaps
Vva.ReferentCut.joinProven_permits
Vva.ReferentCut.alternative_proven
Vva.ReferentCut.joinParent_left
Vva.ReferentCut.joinParent_right
Vva.ReferentCut.joinParents_from
Vva.ReferentCut.joinParents_left
Vva.ReferentCut.joinParents_right
Vva.ReferentCut.vacuousParents_from
Vva.ReferentCut.normalizeSources_sub
Vva.ReferentCut.normalizeSources_keeps
Vva.ReferentCut.normalizeSources_distinct
Vva.ReferentCut.joinLoan_sources
Vva.ReferentCut.joinLoan_distinct
Vva.ReferentCut.joinLoan_live
Vva.ReferentCut.joinLoan_left_sound
Vva.ReferentCut.joinLoan_right_sound
Vva.ReferentCut.merge_left_sound
Vva.ReferentCut.merge_right_sound
Vva.ReferentCut.joinLoan_single_left
Vva.ReferentCut.joinLoan_single_right
Vva.ReferentCut.joined_loan_left
Vva.ReferentCut.joined_loan_right
Vva.ReferentCut.joined_sourced_left
Vva.ReferentCut.joined_sourced_right
Vva.ReferentCut.joined_holder_left
Vva.ReferentCut.joined_holder_right
Vva.ReferentCut.permits_covers
Vva.ReferentCut.walkPaths_names
Vva.ReferentCut.reborrow_loan
Vva.ReferentCut.borrowLoan_sources
Vva.ReferentCut.reborrow_sourced
Vva.ReferentCut.reborrow_names
Vva.ReferentCut.reborrow_linkSound
Vva.ReferentCut.reborrow_from
Vva.ReferentCut.covers_of_distinct
Vva.ReferentCut.backedge_sound
Vva.ReferentCut.backedge_sources
Vva.ReferentCut.loanOf_some
Vva.ReferentCut.loanOf_none
Vva.ReferentCut.linked_entry
Vva.ReferentCut.kept_entry
Vva.ReferentCut.linked_borrow
Vva.ReferentCut.kept_borrow
Vva.ReferentCut.endChild_same
Vva.ReferentCut.linked_finish
Vva.ReferentCut.kept_finish
Vva.ReferentCut.linkSound_joined
Vva.ReferentCut.pushed_sources
Vva.ReferentCut.mergeLoan_kept
Vva.ReferentCut.joined_loan
Vva.ReferentCut.held_merge_left
Vva.ReferentCut.held_merge_right
Vva.ReferentCut.joinLeft_widened_empty
Vva.ReferentCut.joinRight_widened_empty
Vva.ReferentCut.joinLeft_loans_from
Vva.ReferentCut.joinRight_loans_from
Vva.ReferentCut.linked_meet_left
Vva.ReferentCut.kept_meet_left
Vva.ReferentCut.linked_meet_right
Vva.ReferentCut.kept_meet_right
Vva.ReferentCut.find_unique
Vva.ReferentCut.mem_mergeLoans
Vva.ReferentCut.joinLeft_loans
Vva.ReferentCut.joinRight_loans_distinct
Vva.ReferentCut.active_eq
Vva.ReferentCut.tracked_entry
Vva.ReferentCut.tracked_borrow
Vva.ReferentCut.finish_active_sub
Vva.ReferentCut.tracked_finish
Vva.ReferentCut.joinLeft_active
Vva.ReferentCut.tracked_meet_left
Vva.ReferentCut.joinRight_active
Vva.ReferentCut.tracked_meet_right
Vva.ReferentCut.recorded_tracked
Vva.ReferentCut.recorded_linked
Vva.ReferentCut.linked_static
Vva.ReferentCut.kept_static
Vva.ReferentCut.recorded_static
Vva.ReferentCut.recorded_join_left
Vva.ReferentCut.recorded_join_right
Vva.ReferentCut.joinLeft_reads
Vva.ReferentCut.joinRight_reads
Vva.ReferentCut.joinLeft_untaken
Vva.ReferentCut.joinRight_untaken
Vva.ReferentCut.recorded_distinct
Vva.ReferentCut.recorded_vacant_dead
Vva.ReferentCut.live_held
Vva.ReferentCut.recorded_live_held
Vva.ReferentCut.recorded_put_fresh
Vva.ReferentCut.joinRight_loans
Vva.ReferentCut.recorded_kept
Vva.ReferentCut.recorded_access_untouched
Vva.ReferentCut.recorded_write_unread
Vva.ReferentCut.overlapsBound_root
Vva.ReferentCut.conflictsAt_footprint
Vva.ReferentCut.nameCutScan_root
Vva.ReferentCut.endName_storage_root
Vva.ReferentCut.crossed_root
Vva.ReferentCut.root_filter
Vva.ReferentCut.root_filter_candidate
Vva.ReferentCut.candidates_admit
Vva.ReferentCut.bucket_remove
Vva.ReferentCut.bucket_editRoot
Vva.ReferentCut.fold_membership
Vva.ReferentCut.bucket_editSources
Vva.ReferentCut.forTarget_edit
Vva.ReferentCut.indexed_empty
Vva.ReferentCut.Indexed.remove
Vva.ReferentCut.values_remove
Vva.ReferentCut.Indexed.push
Vva.ReferentCut.indexed_fold
Vva.ReferentCut.Indexed.removePlace
Vva.ReferentCut.Indexed.candidates
Vva.ReferentCut.Indexed.admits
Vva.ReferentCut.indexed_ledger_admits
Vva.ReferentCut.lookup_iff
Vva.ReferentCut.Agrees.lookup
Vva.ReferentCut.values_remove_at
Vva.ReferentCut.values_push
Vva.ReferentCut.values_loop
Vva.ReferentCut.Indexed.extend
Vva.ReferentCut.agrees_entry
Vva.ReferentCut.Agrees.borrow
Vva.ReferentCut.Indexed.finish
Vva.ReferentCut.outlive_loan
Vva.ReferentCut.mem_finish_iff
Vva.ReferentCut.Agrees.finish
Vva.ReferentCut.Indexed.merge
Vva.ReferentCut.merge_lookup
Vva.ReferentCut.Agrees.merge
Vva.ReferentCut.snapshot_agrees
Vva.ReferentCut.snapshot_indexed
Vva.ReferentCut.Agrees.enumerate
Vva.ReferentCut.recorded_along
Vva.ReferentCut.Along.sound
Vva.ReferentCut.Along.admits
Vva.ReferentCut.vacant_agreement
Vva.ReferentCut.static_snapshot
Vva.ReferentCut.unique_of_no_exclusive
Vva.ReferentCut.lentMem_lent
Vva.ReferentCut.selfMem_not_lent
Vva.ReferentCut.fact1_countermodel
Vva.ReferentCut.fact1_write_countermodel
Vva.ReferentCut.fact1_old_rule_refuses
Vva.ReferentCut.fact2_countermodel
Vva.ReferentCut.write_back_accepted
Vva.ReferentCut.fact3_counterexample
Vva.ReferentCut.fact3_crossed
Vva.ReferentCut.copy_named
Vva.ReferentCut.copy_reborrow_admitted
Vva.ReferentCut.copy_reborrow_untouched
Vva.ReferentCut.storage_write_admitted
Vva.ReferentCut.storage_write_unread
Vva.ReferentCut.storage_and_referent_apart
Vva.ReferentCut.reborrow_links
Vva.ReferentCut.reborrow_admitted
Vva.ReferentCut.reborrow_descends
Vva.ReferentCut.link_countermodel
Vva.ReferentCut.retired_counterexample
Vva.ReferentCut.sibling_excused
Vva.ReferentCut.sibling_descends
Vva.ReferentCut.borrow_records
Vva.ReferentCut.finish_records
Vva.ReferentCut.reuse_recorded
Vva.ReferentCut.reuse_history
Vva.ReferentCut.stale_link_countermodel
Vva.ReferentCut.copy_records
Vva.ReferentCut.copy_recorded
Vva.ReferentCut.copied_footprint_names_no_loan
Vva.ReferentCut.through_recorded
Vva.ReferentCut.direct_recorded
Vva.ReferentCut.vacuous_join
Vva.ReferentCut.vacuous_join_countermodel
Vva.ReferentCut.joined_write_vacuous
Vva.ReferentCut.apart_recorded
Vva.ReferentCut.one_sided_join
Vva.ReferentCut.one_sided_join_sound
Vva.ReferentCut.flattened_join_countermodel
Vva.ReferentCut.join_recorded
Vva.ReferentCut.vacant_write_recorded
Vva.ReferentCut.vacant_reuse_recorded
Vva.ReferentCut.vacant_dead
Vva.ReferentCut.vacant_borrow_countermodel
Vva.ReferentCut.repeated_holder_countermodel
Vva.ReferentCut.whole_recorded
Vva.ReferentCut.joined_all
Vva.ReferentCut.several_sources_admitted
Vva.ReferentCut.several_recorded
Vva.ReferentCut.several_sources_descend
Vva.ReferentCut.inner_recorded
Vva.ReferentCut.outer_recorded
Vva.ReferentCut.merged_loans
Vva.ReferentCut.inherited_walk_countermodel
Vva.ReferentCut.reborrow_records
Vva.ReferentCut.shared_reborrow_records
Vva.ReferentCut.shared_recorded
Vva.ReferentCut.shared_joined
Vva.ReferentCut.copy_several_records
Vva.ReferentCut.copy_several_sound
Vva.ReferentCut.one_sided_copy
Vva.ReferentCut.twin_referents
Vva.ReferentCut.backedge_restored
Vva.ReferentCut.sameSet_needs_distinct
Vva.ReferentCut.loop_rule_prunes
Vva.ReferentCut.old_text_agrees_on_storage
Vva.ReferentCut.old_covers_agrees_on_storage
Vva.ReferentCut.old_text_uncovered
Vva.ReferentCut.old_covers_unpermitted
Vva.ReferentCut.old_text_prunes_referent
Vva.ReferentCut.old_pruned_access_untouched
Vva.ReferentCut.old_pruned_write_unread
Vva.ReferentCut.old_text_untyped_control
Vva.ReferentCut.retain_recorded
Vva.ReferentCut.retained_crossed_refused
Vva.ReferentCut.retained_root_filter
Vva.ReferentCut.released_admitted
Vva.ReferentCut.retained_reindexed
Vva.ReferentCut.replacement_clears
Vva.ReferentCut.nullMem_fields
Vva.ReferentCut.nullMem_lent
Vva.ReferentCut.arm_state
Vva.ReferentCut.both_recorded
Vva.ReferentCut.mergeLoan_sources
Vva.ReferentCut.both_null_fields
Vva.ReferentCut.static_join_unreached
Vva.ReferentCut.static_join_recorded
Vva.ReferentCut.static_join_untouched
Vva.ReferentCut.unstatic_join_countermodel
NAMES
[ "$(wc -l <audit.names)" -eq 297 ] || refuse 'expected 297 named results'
sh "$here/check-axioms.sh" "$out/audit.imports" "$out/audit.names" "$out/audit"
cat audit.log

# The kernel must refute each weakened reading: that the test without the
# crossed storages, without the link or without the retired footprints
# refuses its counterexample, that the test refuses what a link or the cut
# excuses, that the rule before the cut admitted the copy, that the two
# dropped facts hold in their memories, that the two texts of `bound_covers`
# agree on a referent, that the end of a holder leaves a link to it live,
# that the test tells a live link from a retired one the wrong way, that a
# shared borrow keeps links past a stored shared reference, that a copy
# keeps a live link to the holder it copied, that a join keeps a link proven
# for a source of the path that lacked it, that it leaves a vacuous link
# unproven, that `same_set` tells a repeated source from another one, that
# a backedge is accepted with a retired link the loop entry lacks, that the
# test refuses a read through a holder with several sources which a link of
# both paths excuses, that the walk leaves a link of one path proven for
# the end of the other, that the walk with the links of its paths taken
# together refuses the write the kernel walk refuses, that a link
# proven for one referent name covers another name of the same cell, that a
# shared borrow through a holder with several sources keeps links past a
# stored shared reference, that a copy through such a holder keeps a live
# link to it, that the copy has a link of one path proven for the end of
# the other, that a holder with a loan on the other path only holds a
# reference after a join, that the join drops its loan, that it is a
# destination while it has the loan, that every loan has one source after
# a join, that such a holder is live after the join, that it is not
# possibly live, that it is live for the run that holds a reference in
# it, that the read of a referent through a parameter conflicts with a
# retained exclusive footprint by its source and not by the slot it crossed
# alone, that the index lists the shared holder of that footprint for no
# root a read asks, that the index taken at the kind of the carrier lists
# it, that the twin with the holder ended refuses the read, that `*w.r`
# names a cell in the memory where `w.r` holds no reference, that the
# state of an arm is `Static` with a source that lacks its cut, with a live
# link to a holder that has no loan, with two loans for one holder and with
# a holder that has a loan and is not possibly live, that the join drops
# the loan of the arm the run skipped, that its holder is live after the
# join, and that the test refuses the write of another field after it.
wrong() {
    printf 'import ReferentCutControls\nopen Vva.ReferentCut in\nexample : %s := by decide\n' "$2" >"$1.lean"
    status=0
    "$LEAN" -j1 -DwarningAsError=true "$1.lean" >"$1.log" 2>&1 || status=$?
    if [ "$status" -ne 1 ] ||
        ! grep -Fq "error: tactic 'decide' proved that the proposition" "$1.log" ||
        ! grep -Fxq 'is false' "$1.log"; then
        cat "$1.log" >&2
        refuse "expected the kernel to refute $1"
    fi
}
copied='[{ retiredK with retired := some { endedK with instruction := none } }]'
wrong WithoutCrossed 'refusesWithoutCrossed (exclusiveR.loan true) (wholeW.place readRA) false = true'
wrong CutRefuses 'refuses (exclusiveAll.loan true) (copyOutside.place [Proj.field 0]) false = true'
wrong OldAdmits 'refuses (exclusiveAll.loan true) ((uncut copyOutside).place [Proj.field 0]) false = false'
wrong ForeignWrite 'checkExternalWrite storageR true [storageX] = true'
wrong SelfOutside 'den world selfMem 0 [Proj.field 0, Proj.deref true] = some outside'
wrong WithoutLink 'refuses (exclusiveAll.loan true) ({ reborrowX with links := [] }.place []) true = false'
wrong LinkRefuses 'refuses (exclusiveAll.loan true) (stray.place []) false = true'
wrong WithoutRetired 'refusesOwnSources (laterX.loan true) (wholeW.place [Proj.field 0]) false = true'
wrong SiblingRefused 'refuses (laterR.loan true) (laterX.place []) true = true'
wrong CopiedExcuses "refuses ({ laterR with links := $copied }.loan true) ({ laterX with links := $copied }.place []) true = false"
wrong OldCovers 'boundCovers storageAll referentName = true'
wrong OldPruneKeeps '(pruneCoveredOld referentCarrier).parents = referentCarrier.parents'
wrong CutPruneDrops '(pruneCovered referentCarrier).parents = []'
wrong UntypedRefused 'refuses (pruneCoveredOld untypedCarrier) (otherCopy.place []) false = true'
wrong EndKeepsLive '(Held.outlive heldE.loan 7 { holder := earlierX, mutable := true }).holder.links = earlierX.links'
wrong StaleRefused 'refuses (exclusiveAll.loan true) (earlierX.place []) true = true'
wrong RetiredAdmitted 'refuses (exclusiveAll.loan true) (laterX.place []) true = false'
wrong SharedKeepsLinks '(heldE.borrow readRA 9 false outside).holder.links = (heldE.borrow readRA 9 true outside).holder.links'
joined='joinLoan (earlierX.loan true)'
wrong CopyKeepsLive '(heldS.borrow [Proj.field 1] 11 false cellX).holder.links.any (fun p => p.live 10) = true'
wrong JoinFlattens "($joined (directR.loan true) [0, 1, 5] [0, 1, 5]).parents = [linkE, linkW]"
wrong JoinSharedSource "($joined (directX.loan true) [0, 1, 5] [0, 1, 5]).parents.any (fun p => p.live 1 && p.definite) = true"
wrong VacuousUnproven "($joined (directX.loan true) [0, 1, 5] [0, 5]).parents.any (fun p => p.live 1 && p.definite) = false"
wrong SameSetDistinct 'sameSet [storageX, storageX] [storageX, storageR] = false'
wrong BackedgeKeepsLink 'Loan.same { loopCarrier with parents := [] } loopCarrier = true'
wrong SeveralRefused 'refuses (exclusiveAll.loan true) (joinedAll.place readRA) false = true'
wrong WalkFlattens '(mergedOuter.place []).parents.any (fun p => p.live 1 && p.covers storageX) = true'
wrong InheritedRefuses 'refuses mergedK (inheritedPlace mergedOuter []) true = true'
wrong TwinCovered 'linkER.covers twinName = true'
wrong SeveralKeepsLinks '(joinedAll.reborrow true readRA 3 false outside).links = (joinedAll.reborrow true readRA 3 true outside).links'
copy='(sharedOuter.reborrow false [Proj.field 0] 3 false cellXA).links'
wrong CopySeveralLive "$copy.any (fun p => p.live 5) = true"
wrong CopyFlattens "$copy.any (fun p => p.live 1 && p.covers storageXA) = true"
wrong VacantHeld 'vacantLedger.held.any (fun g => decide (g.holder.id = 1)) = true'
wrong VacantDropped 'vacantLedger.vacant = []'
wrong VacantFresh '1 ∉ vacantLedger.active'
wrong JoinSingle 'severalLedger.held.all (fun g => decide (g.holder.sources = [g.holder.source])) = true'
wrong VacantLive '1 ∈ vacantLedger.live'
wrong VacantUnowned '1 ∉ vacantLedger.maybeLive'
wrong KeptLive '1 ∈ (throughLedger.joinLeft directLedger).live'
wrong RetainedBySource 'refusesWithoutCrossed retainedS.loan (wholeW.place readR) false = true'
wrong RetainedUnindexed 'retainedS.loan.indexed 0 true = false'
wrong CarrierIndexed 'retainedS.loan.carrierCandidate (wholeW.place readR) false = true'
wrong ReleasedRefused 'releasedLedger.loans.any (fun g => refuses g (wholeW.place readR) false) = true'
# An ended exclusive parent is reindexed at its own kind. Removal
# clears both maps, and overwriting the value alone leaves a stale read.
wrong RetiredMissing '5 ∉ retainedTable.candidates (wholeW.place readR) false'
wrong MutableLeft '5 ∈ (retainedTable.remove 5).forTarget 0 true'
wrong EmptyKept '(retainedTable.remove 5).targets 0 = some []'
wrong ReplacementStale '5 ∈ (retainedTable.push nextLoan).candidates (wholeW.place readR) false'
wrong OverwriteClears '5 ∉ staleTable.candidates (wholeW.place readR) false'
# Replacing the join by a copy of the right loan loses a link. Skipping
# the child leaves it live. Push prunes and extend visits both loans.
wrong MergeCopiesRight 'vacantTable.values 5 = some (directX.loan true)'
wrong EndSkipsChild 'endedTable.values 5 = some (earlierX.loan true)'
wrong PushUnpruned '(Loans.empty.push loopCarrier).values 7 = some loopCarrier'
wrong ExtendDropsLoan '(Loans.empty.extend [heldW.loan, heldE.loan]).values 0 = none'
wrong StaticReplayed '(Loans.empty.extend loopSnapshot.loans).values 7 = some loopCarrier'
wrong ArmDenotes 'den world nullMem 0 [Proj.field 0, Proj.deref true] = some outside'
wrong UncutStatic 'Static [uncutS, heldW.loan] [12, 0]'
wrong DanglingStatic 'Static [danglingS, heldW.loan] [12, 0]'
wrong RepeatedStatic 'Static [armS, armS, heldW.loan] [12, 0]'
wrong UnownedStatic 'Static [armS, heldW.loan] [0]'
wrong SkipDropsArm 'skipLedger.vacant = []'
wrong SkipLive '12 ∈ skipLedger.live'
wrong SkipWriteRefused 'skipTLedger.loans.any (fun g => refuses g (wholeW.place [Proj.field 2]) true) = true'
for module in $modules; do cmp "src/$module.lean" "$here/$module.lean"; done
echo 'Referent cut passed: 62 kernel functions and 15 blocks bound, 297 results audited, 60 weakened readings refuted'
