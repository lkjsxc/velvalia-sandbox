# Client-pinned import laws

The client indexes a 101-entry table using `quota::clamp(i64) -> i64`. Rust
accepts a dependency update with the same signature even when the new result
can exceed 100. Running the updated client then panics on the table index.

The [requirement](units/quota.law) pins the interval 0 through 100 at all
three checked direct calls. The lawful provider publishes and prints
`cells=2`. Both provider mutations fail publication on the upper bound.
The redirect fails at the altered call while the two other calls still
select the lawful provider. The unannotated clamp retains the same proof.

Run `tools/real-programs/beyond-census.sh --check 14-client-pinned-law`.
Run `bash tools/signed-result-range-test.sh target/velvalia` for exact PC,
query, endpoint and cache-reuse controls. See the [unit law contract](../../../docs/units.md#required-scalar-import-laws).
