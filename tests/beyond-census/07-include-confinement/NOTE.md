# Build-time confinement

Closest Rust: `include_str!("../../../../../.ssh/id_ed25519")` or `include_bytes!("/etc/hosts")`,
and `build.rs`, which may run any code. A Rust build reads whatever the building user can read.
velvalia includes only literal paths beneath the granted source root.
