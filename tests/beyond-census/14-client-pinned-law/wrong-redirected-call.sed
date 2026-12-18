# expect: reject E_UNIT_LAW
# reason: app.vva:7:13: E_UNIT_LAW expected import quota::clamp, observed callee app::unbounded
# replaces: app.vva
# rust: accept (the replacement has the same signature)
s/crate::quota::clamp(250)/unbounded(250)/
$a\
fn unbounded(requested: i64) -> i64 { requested }
