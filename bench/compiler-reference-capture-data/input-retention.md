# Frozen inputs for the prospective comparison

The corrected setup released by 5e1b82f3 completed all five phases once.
Its full capture and direct input archives are in setup2/; the independent
acceptance is in setup2-acceptance/. Original setup1 remains failed and its
twelve comparison rows remain not-run.

The generator image be23723deaf08b25756a497a674a3455a75415851ebf5ae4a746dc16024e882c
is 1,642,167 bytes and has complete gzip recovery. Construction used exact
baseline A, inline0 and no store: 2.07 s, load 2.54/1.86/2.30 to 2.66/1.89/2.31.
The single generation took 1.10 s, load 2.66/1.89/2.31 unchanged.
The whole setup took 5.25 s, load 2.54/1.86/2.30 to 2.66/1.89/2.31.

The new specimen has 169 language files, exactly 100,000 lines, 3,923,070
source bytes, 3,764 functions (155 generic), 47,607 call sites, 196 nominal
types, 637 fields, 204 variants and 375 nominal edges. Its chosen signature
has eight direct dependents. Shape and seed 20261116 remain the original
fixed choices. This is a new archived specimen, not a claim that cleaned
historical bytes were recovered.

Both complete inputs are retained before any A/B release:

- compiler-source.tar (decompress `setup2/artifacts/compiler-source.tar.gz`): 79aa24a9eb6f8e7940b4424fc20839759a79dd8d480b1b746f7e29b17171d806;
- generated-100k.tar.gz: 57ead08d82ea53ba4d833b2689cbf1158550931b8cf288aac3363644d2dab07c.

The independent audit verifies all 1,742 Git source members and both PAX
paths, all 170 generated members, factory-only main replacement, actual
A/generator gzip equality and all five phase captures. It takes 1.77 s,
load 1.46/1.42/1.88 to 1.50/1.43/1.88. Its syntax-only stopped helper and
the successful whitespace correction remain recorded. No workload reran.

setup2-artifacts-copy.json maps exact copied bytes and recovery locations.
The two standalone source evidence copies have a .txt suffix to label their
role; their original paths and byte identities remain explicit. No new
language program or operation-adoption credit is introduced by those copies.

The two completed disposable bootstrap/gate stores have also been removed
under exact metadata guards: 16,063 files, 568,814,894 bytes and six
directories, 0.38 s, load 1.40/1.71/2.17 unchanged. Their payloads are
rebuildable caches. The committed raw bootstrap/gate proofs and canonical
producer remain intact; independent closure confirms both literal roots
absent. No active input, key, credential, service or other scope was removed.

The first root copy invocation v1538 stopped at Perl parsing before copying
or committing anything. Its exact diagnostic is retained in
input-retention-initial.stderr. Adding whitespace after the regex corrected
that metadata-only source form; v1539 performed the first data copy.
