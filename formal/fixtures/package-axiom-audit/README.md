# Package axiom audit controls

`forbidden-wrapped.txt` is the complete output captured by Claude's Lean 4.19.0
review reproduction, which the old per-line audit accepted. The theorem name
forces its disallowed dependencies onto continuation lines. No Lean execution
is needed to reproduce the audit failure from these captured bytes.

`allowed-wrapped.txt` keeps a wrapped list containing only the permitted axioms.
`unknown-wrapped.txt` requires a complete allowlist check, independently of the
explicit forbidden-name filter, after an earlier valid record.
`unterminated.txt` checks that incomplete dependency output fails closed.

`formal/check-package-axiom-audit.sh` also checks each explicitly forbidden name
outside dependency records, an empty module log, and malformed list separators.
