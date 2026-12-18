# Closure proposal: completed copy-site evidence

Prepared 2026-11-16 against main e0b21e66659dc1830a5bebddf0c1f30fd2d8fa94.
This is a recovery map and disposal proposal, not a cleanup command or guard.
Root has stated that the old consumers are finished. No deletion is authorized
by this file; root will close the scopes separately after retaining this proposal.
The new scalar worktree, keys, services and every unlisted target sibling are
outside the scope.

M = /home/coder/workspace/velvalia
O = /home/coder/workspace/velvalia-compiler-scale-refusal-20261116
All bench paths below are committed paths beneath M.

## Exact proposed scopes

| Scope beneath the named target | Files | Logical bytes | Recovery |
|---|---:|---:|---|
| M/target/compiler-copy-sites-evidence.20261116-2 | 175 | 20,380,632 | Same relative files under bench/compiler-profile-copy-sites-cohort-2-data |
| M/target/compiler-copy-sites-run.20261116-2 | 186 | 303,101,265 | Per-class map below; two generated images explicitly disposable |
| M/target/compiler-copy-sites-census-output.20261116-1 | 346 | 59,162,904 | Same root/member paths in bench/compiler-copy-sites-census-extraction-data/raw-extraction.tar.gz |
| M/target/compiler-copy-sites-census-evidence.20261116-1 | 10 | 971 | Same root/member paths in that extraction archive |
| O/target/compiler-copy-sites-docs | 17 | 168,851 | bench/compiler-copy-sites-data/proposals/docs.tar.gz, prefix compiler-copy-sites-docs/ |
| O/target/compiler-copy-sites-measurement-plan | 20 | 79,222 | Four direct copies plus sixteen exact launcher byte ranges below |
| O/target/compiler-copy-sites-ci.43872738366.M8M145 | 140 | 306,068 | bench/compiler-copy-sites-data/ci-43872738366/raw-ci.tar.gz, root ./ |
| O/target/compiler-copy-sites-preflight-diagnostic.kGyrqc | 52 | 148,701 | Same relative files under bench/compiler-profile-copy-sites-cohort-1-refusal-data/diagnostic |
| O/target/compiler-copy-sites-acceptance.20261116-2.FFPpPx | 208 | 2,060,223 | bench/compiler-profile-copy-sites-cohort-2-acceptance/raw-audit.tar.gz, root ./ |
| O/target/compiler-copy-sites-census-audit.20261116-1.fIdBSp | 33 | 175,337 | Same relative files under bench/compiler-copy-sites-census-acceptance |
| O/target/compiler-copy-sites-fn5719-review.20261116-1.bcni8c | 17 | 47,745 | Same relative files under bench/compiler-copy-sites-census-fn5719-data |

Total: 1,204 regular files, 385,631,919 logical bytes, 87 descendant
directories plus the eleven roots. These are logical sizes, not a claim about
physical space reclaimed. This proposal itself is outside those eleven roots.

The 175 main evidence files and 467 files across the six directly mapped old
scopes byte-compare to their stated recoveries. Each archive/direct recovery
used for those old scopes was also checked against its committed Git blob.
The measurement preparation's twenty files are all exactly recoverable below.
There is no remaining gap requiring a new payload copy.

## Held run: 186-file partition

- source/: 172 frozen inputs, recoverable at the same repository paths from
  Git 26bf2c3c021dd79810a81fa1d9054d59f3768b06. The committed before/after
  inventories and accepted cohort audit retain exact input identities.
- producer: recover by decompressing seed/velvalia.gz from
  7d0731e99aeaf241c4334fc5ff065a341fb388c8. Uncompressed identity:
  6cd52308aba91d6f84396e6f999ffba6d97eb7ccbacbb6bec654c31fee7bdacc,
  32,584,542 bytes.
- expected, output-ordinary, output-profile: each is the frozen seed output
  from 26bf2c3c021dd79810a81fa1d9054d59f3768b06, SHA-256
  8ca3225bebb5738376479d7556cd6d88b666805391fd2477331523ee6c666132,
  16,228,028 bytes. The accepted oracle comparisons remain committed.
- producer-profile64.samples.00000000000002892325: recover from
  bench/compiler-profile-copy-sites-cohort-2-data/artifacts/
  7849d4dd69906491d07664f493eb0f4fd8340cfde3760f6e4f168dbbde95f302.profile.vvaprof.gz.
  Uncompressed length is 55,464,197 bytes.
- selected-native.vvair: recover from the same artifacts directory's
  32c0f43dbde125e43f2ca5a0c6d8548ba0f1774ce3b51bc62d94a6488af0fdca.selected.vvair.gz.
  Uncompressed length is 57,649,044 bytes.
- accounting.pl: exact committed bench/compiler-profile-copy-account.pl,
  SHA-256 0f938e92e961d94581f4424804f798c67cb168269af3de0734f4e7703d8fcb57,
  31,550 bytes.
- owner-cwd, owner-pid, owner-repository, owner-start: exact respective
  committed cohort-2-data/cwd, owner-pid, owner-repository, owner-start.
- owner-evidence: exact ./evidence.path in committed raw-audit.tar.gz;
  79 bytes, SHA-256
  e849d293d775a61dc00b6e0724e1eb54a16eb4acddf9f4bab0cacbad9b7a8831.

The remaining two files are approved disposable generated executables:

| File | Bytes | SHA-256 |
|---|---:|---|
| producer-ordinary64 | 22,936,514 | 20cfe7aae7dddba36da8edca9b56e17f8983bed7e48eed965ce0a01d43b40856 |
| producer-profile64 | 78,470,677 | eb4ab30d00979292937e2f7e25ec61c1d43bbea49c8b1a86185d8b6a6799c95c |

Their 101,407,191 bytes need no duplicate archive. Exact hashes, construction
argv, input/producer identity, stats, captures and completed execution/oracle
evidence remain in the committed cohort. No future consumer requires the images,
per root's explicit direction.

The profile/IR round trips, seed/output identities and 172 input identities
were established by the accepted cohort audit. This closure preparation did
not rerun that audit, a compiler, a decoder, or either generated image.

## Measurement preparation: no helper gap

Four files map directly:

| Old basename | Committed recovery |
|---|---|
| compiler-profile-copy-sites-measurement-plan.md | bench/compiler-profile-copy-sites-measurement-plan.md |
| compiler-profile-copy-sites-release.example.json | bench/compiler-profile-copy-sites-release.example.json |
| launcher-preparation.md | bench/compiler-profile-copy-sites-preparation-data/launcher-preparation.md |
| compiler-profile-copy-sites.sh | bench/compiler-profile-copy-sites-cohort-1-refusal-data/diagnostic/compiler-profile-copy-sites.original.sh |

The retained original launcher is 28,306 bytes, SHA-256
47d085bc0cf1b0a48be56fcfda8efcec5cba85162dcdf9031f5da5ba7e6140e6.
Each static/NAME.pl and static-v2/NAME.pl is an identical, exact byte slice
of that committed launcher, with no prefix, suffix or newline reconstruction:

| NAME | Zero-based byte offset | Bytes | SHA-256 |
|---|---:|---:|---|
| INLINE_1 | 853 | 642 | 6177fccaef7e0d999c51d74611d26a2ab3d27400a0581012e4fbab450852bcac |
| INLINE_2 | 12107 | 248 | 4d2effe3b7a5e5b0b09ac2253d12e52338cac33f10421be2f4257b75846253e3 |
| INLINE_3 | 16540 | 52 | 6a6db7dab5761d6b8f744b54142bed02f40a3f10f28f2a2eeb64bc8aff55b29f |
| INLINE_4 | 16540 | 52 | 6a6db7dab5761d6b8f744b54142bed02f40a3f10f28f2a2eeb64bc8aff55b29f |
| PERL_CAPTURE | 17630 | 1833 | 98518975ab646aee93e4a9d4666166c457ac4b2eff4ad28084988875d957dab6 |
| PERL_INVENTORY | 14594 | 607 | b8d08e5765507b96d090295c5be7547530ac4e52eb2c6748d0e046076d44f055 |
| PERL_PREFLIGHT | 3644 | 8413 | ed1514cb13defccdf1e6fd16cec963152c69d316d6ad3a01b1a8ba962fad9425 |
| PERL_STATS | 19850 | 1394 | fda6e2c585d94b1a79982520193ec997b309cbcee813e9ff28ca409c84b8084a |

INLINE_3 and INLINE_4 contain the same bytes; the table intentionally uses the
same verified recovery occurrence. Extracted helpers were read, never executed.

## Retention pins and scope of verification

- cohort-2-data/manifest.sha256:
  30042317e420b1db9919ad7af4f4561f2731ec59b3414e3f2385be6300d88726.
- docs.tar.gz:
  ce532246b87b69fc81af8b8edebfe4a55e3f18c298f8bdb806cd9189cdced926.
- raw-ci.tar.gz:
  12197424fe9194642cae806776e8100498dd8c19d50470ce7784416c0b2f4ab5.
- raw-audit.tar.gz:
  2e428b8a01bd00d8780c04c3ab22dbb1b6782b3091a591be63a9bb3f65813ac0.
- raw-extraction.tar.gz:
  babfaf4cbcaebb16fb146e142d96b98890907bb47a6f0abe576df8bcb9d1ab46.
  Existing root-retention.json, SHA-256
  a36d62e7f3eaf4336059de4cac18bef4688ec5da5072653e8a821e501357e676,
  records exact recovery of all 346 output plus ten capture files. This existing
  accepted archive comparison was not repeated.

Read-only gateway requests 215 and 217-220 retain the scoped metadata,
byte comparisons and helper range matches. Request 214's bounded discovery
pipeline ended 141 when head closed its pipe; the subsequent specific mapping
requests completed with status 0 and empty stderr. No deleted source, mutation
of old results, compiler/profile workload, process/FD inspection, key access,
new cleanup guard or new consumer is part of this preparation.
