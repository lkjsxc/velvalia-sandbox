# The root rule for `resolve_origin`, measured before it enters the checker

```sh
LEAN=/absolute/path/to/lean-4.19.0/bin/lean sh formal/check-origin-rule.sh
```

This changes no checker code. It records what the production checker does today on
18 programs, what three scratch patches of the rule did on the same programs, and
what a model decides about the rule's open points.

## The rule under review

`resolve_origin` (`src/check/kernel.vva:909-996`) links a borrow to every holder it
dereferences. For `&(*s).items[0]`, with `s: &mut It` and `items: &[T]`, the item is
linked to `s` and to the storage of `it.items`, although it lives in the slice.
The proposal: when a shared borrow steps through a holder whose stored reference is
shared and copyable at that instruction, continue from that loan's own sources and
parents, discard the links gathered before it, and add no link for the holder.

## Recommendation

Adopt the rule narrowed to the copy-form verdicts, in the footprint form measured
below; do not adopt it as written. As written the rule accepts three programs that
are refused today: `gap-direct`, which is the intended change, and also
`sibling-direct` and `sibling-copy`. The last one shows that the rule does not
reduce the direct form to the copy form. It changes the copy form too, because
`&t.a` is itself a shared borrow through the shared holder `t`, so every shared
reborrow loses the footprint of the reference it went through. Both extra
acceptances are sound in the model's store (`item_survives_holder_write`), but they
widen the language for a reason unrelated to the gap, and their reach beyond these
programs was not measured. The footprint form replaces the gathered links with one
retired link that carries the stored loan's sources. It accepts `gap-direct` and
keeps the exact text of every other refusal except `cycle-around`, whose
diagnostic moves while the program stays refused. Before it lands the checker
owner has to choose the identity of that retired link (the scratch used the
borrow's instruction, which can repeat across loop iterations), keep the rule off
exclusive holders (`stored-mut-read` and `stored-mut-outlive` detect the mistake)
and run the full gate. The scratch compilers saw only these 18 programs and the
compiler's own source.

## Measured verdicts

[measured.tsv](measured.tsv) holds the first diagnostic of each program in four
columns, without the file name. Every refusal has the same second line
(`E_BLOCKED remaining semantic analysis: each invalid IR body stops at its
diagnostic; no artifact is produced`), and every acceptance writes nothing. The
runner rebuilds the first column from the stored seed and checks the README's
statements about the other three against the table. It cannot rebuild them.

| Program | Today | Rule as written | Misapplied to `&mut` | Footprint form |
| --- | --- | --- | --- | --- |
| `gap-direct` | refused at 4:13 | **accepted** | accepted | **accepted** |
| `sibling-direct` | refused at 6:5 | **accepted** | accepted | same refusal |
| `sibling-copy` | refused at 6:5 | **accepted** | accepted | same refusal |
| `gap-copy`, `overwrite-direct`, `overwrite-copy`, `sibling-plain`, `sibling-direct-quiet` | accepted | accepted | accepted | accepted |
| `stored-mut`, `guard`, `holder-borrowed`, `referent-dead`, `referent-mutated` | refused | same refusal | same refusal | same refusal |
| `stored-mut-outlive` | refused at 4:13, `m conflicts with shared borrow held by $` | same refusal | refused at 5:5, `v[$] conflicts with shared borrow held by x` | same refusal |
| `stored-mut-read` | accepted | accepted | **refused** at 6:5, `x.* conflicts with exclusive borrow held by m.items` | accepted |
| `cycle-store`, `cycle-near` | refused | same refusal | same refusal | same refusal |
| `cycle-around` | refused at 7:109, `reference-bearing value has incomplete source provenance` | refused at 2:5, `b conflicts with shared borrow held by a.r::Some.0` | as under the rule | as under the rule |

"Same refusal" means the same bytes. `sibling-direct` flips, as predicted.
`sibling-copy` was predicted to stay refused and does not.

Each scratch compiler also checked the compiler's own unpatched source
(`check src/main.vva`). The rule, the footprint form and the unpatched control
each accepted it in about three minutes. The compiler with the rule misapplied
to `&mut` printed nothing for 21 minutes and was stopped; whether it would have
ended was not investigated.

### The scratch patches

The three columns come from compilers built by the stored seed from the source at
`a6f34d86` with one uncommitted change, in a scratch worktree that is removed.
The patch text, the build and run scripts, the hashes of the four compilers and
every captured output are in
`~/.local/state/crew-m3/reports/vva-owner-refuse-mythos-1215/`
(`patch.py`, sha256 `e2f70933baae735d9df1073f9a4dda8bf85103f4d8b89166eb01bfe149389723`).
A fourth compiler built the same way from the unchanged source gives the seed's
bytes on all 18 programs.

Each patch adds a copy of `resolve_origin` that only `Op::Borrow` and
`Op::SliceBorrow` with `mutable == false` use for the loan they record. `access`
and every other caller keep today's function, so the read of each holder, frozen
storage and absent storage are checked as today. In the copy, a step through a
holder applies the rule when all of these hold:

1. The dereference is one the borrow wrote, not one inside a loan's source. This
   names the place whose type and readability the next two tests need.
2. The stored loan is shared and the written holder's type is a shared `Ref`. A
   guard never qualifies.
3. `access(state, written_holder, false, 0)` succeeds: the holder could be copied.

A step that applies the rule starts the path from empty, adds no link for the
holder, replaces the permissions gathered so far with the stored loan's own (the
copy form carries only those), and continues with the stored loan's parents. All
stepped holders are also kept in a separate list that the cycle test consults.

- **Rule as written**: exactly the above.
- **Misapplied to `&mut`**: test 2 accepts any `Ref` and ignores the stored
  loan's mutability. Guards stay excluded, so the `guard` row cannot detect it.
- **Footprint form**: the rule, plus one link for the holder that is already
  retired at the borrow, with the stored loan's sources and `mutable: false`.

## The cycle as a termination case

`cycle-store` tries to store two holders that point at each other's owner. The
second store is refused today and under every patch, so no such state exists on
one path. A join makes it in the abstract state: in `cycle-near` and
`cycle-around` one branch stores `a.r = Some(&b)` and the other `b.r = Some(&a)`.
Every checker returned a verdict on both; none ran into the 60 second limit.

`cycle-near` walks three holders and is refused only when the owners die.
`cycle-around` walks a fourth step, which returns to `a.r`. Today the guard in
`resolve_origin` skips the repeated holder and leaves its dereference in the
recorded source; the next read through that source is refused as incomplete
provenance. This account of the 7:109 refusal is a reading of the kernel text
that fits the diagnostic, not a trace. Under the patches each step consumes one
written dereference and starts from the stored loan's resolved sources, so the
walk completes and the program is refused when the owners die.

The model's `unguarded_cycle_never_ends` needs two loans whose sources dereference
each other. No program here reaches that state. Test 1 also keeps the rule off
dereferences inside a source, so each application consumes a written dereference
and ordinary steps keep their links. A patch without the kept list was not built.

## What the model decides

`formal/OriginRule.lean` imports the Slice 1 ancestry model unchanged
(`AncestryJoin`, `AncestryGhost`, pinned by hash to the unlanded commit `71c7dc4d`).

1. **Reduction.** `rule_step_shared`, `copy_step` and `rule_forgets_path` hold for
   every state: the rule's step and the copy form's step run the same continuation,
   seeded with nothing and with the one link to the temporary. `gap_rule_is_copy_form`
   computes both rows for the quoted borrow. The model evaluates the copy form's
   own borrow with today's step. The measurement shows the rule applies there as
   well, which is why `sibling-copy` flips.
2. **Exclusive holder.** `rule_step_exclusive` and `stored_mut_rule_keeps_link`: the
   rule changes nothing there, and `no_copy_form_for_exclusive` shows there is no
   copy form to reduce to. `exclusive_holder_refuted`: the unlinked item's first use
   is refused beside its own lender, which `stored-mut-read` now shows in the
   checker. The runner requires the kernel to refute the two opposite claims. In
   the store, `exclusive_holder_writes_item` gives the write that an untied item
   would observe, and `shared_holder_cannot_write` shows a shared holder offers none.
3. **The dropped link is not vacuous.** `dropped_link_not_vacuous`: when the copied
   reference ends, today's item keeps that reference's whole footprint and a write to
   a sibling field is refused; the rule's item is bounded by its own field. The write
   cannot reach the item (`item_survives_holder_write`), so accepting it is sound in
   this store.
4. **Termination.** In this fragment each step consumes one dereference, so `walk`
   is structural and needs no guard. Where a loan source contains a dereference,
   `unguarded_cycle_never_ends` shows that discarding the links, which are the cycle
   guard, loops for every fuel, and `guarded_cycle_ends` shows a kept visited set ends it.
5. **Outer effects.** Not modelled. `scoped::Effects::check` skips an effect the
   access holds, so effects are permissions and dropping the outer ones can only
   refuse more. The patches drop them, as the copy form does. No program here
   carries an effect, so this choice is unmeasured.

The runner also quotes five instructions of `gap-copy` and two of
`sibling-direct-quiet` from the IR the checker admitted. Refused programs emit no
IR, so `gap-direct` and `stored-mut` are bound by their diagnostics only.

## Trusted assumptions and limits

- The model is hand-written from the kernel text. No theorem relates `walk`,
  `useRefused`, `endLink` or `writeRefused` to the production functions, or to
  the scratch patches.
- Places are field paths of local roots; an index is written as a field. No
  partitions, joins of several sources in one borrow, enum activity, calls or guards.
  The `guard` and cycle rows are pinned by the checker only.
- The three patched columns are a record. They are reproducible only from the
  report directory above, and they cover these 18 programs.
- `Parent::covers` after a join is outside this slice.

## Landed

The footprint form entered the checker in `6eec4b83` (main `0e7d7959`), with
the link identity `instruction: None`, the rule kept off exclusive holders and a
full gate. `check-origin-rule.sh` accepts either whole column: a compiler built
before that commit gives the `today` column, one built after it gives the
`footprint` column. The stored seed lags the checker until its next refresh.
