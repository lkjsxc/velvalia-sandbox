# Attenuated capabilities

Closest Rust: `fn index(docs: &Path)`. Rust has no read-only directory type: anything holding
a path may create, truncate or delete. `std::fs::File` opened read-only still has `write_all`
(failing at run time). velvalia's `ReadDirectory` and `ReadFile` have no write operations,
so both twins are refused at check. The refusal is reported as `E_UNSUPPORTED` (missing
method), which is accurate but not an authority-specific diagnostic.
