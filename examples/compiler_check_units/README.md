# Real checker partition (Track E1)

The manifest declares the real compiler IR/transport foundation, the pure
checker and a consumer of its admitted IR/proof APIs. The source files are
authoritative under src/; this fixture only supplies module roots and a probe.
The staging script translates known crate-root qualifications to the unit
mounts. It does not generate alternative implementations or relax visibility.

Run from the repository root:

    bash tools/compiler-check-units-test.sh target/velvalia

Set VELVALIA_COMPILER_CHECK_KEEP=1 to retain measured output, image digests,
unit details, timings and the staged source directory under target/.

The probe admits raw IR via the binary codec and real check_all, verifies a
Track D1 result lower bound, rechecks a changed body and rejects an invalid
return. The same staged modules form the whole-program comparison. The
suite mutates staged copies only. Native unit reuse/relink is compared to
whole-program native and interpreter semantics.

This is not a unit-built compiler: the CLI, front end, native backend and
remaining compiler dependency graph are not independently migrated here.
