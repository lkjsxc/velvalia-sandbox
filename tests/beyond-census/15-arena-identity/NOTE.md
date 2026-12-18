# Branded handles

Closest Rust: `slotmap::SlotMap<DefaultKey, Node>` or a typed arena: keys are not branded by
their map, so a key from another map of the same type silently addresses a different element
(or misses). GhostCell-style invariant-lifetime brands can refuse it, but only by opting in to
a closure-scoped API that every owning struct and function signature must carry.

velvalia infers each handle's arena through signatures, owning structs, collections and
returns, and refuses the foreign handle before publication (`E_BRAND`, located at the call
that carries it into `path_weight`). The right program is unchanged; the control keeps two
same-Kind arenas side by side and moves a handle on purpose with `Arena::recognize`.
