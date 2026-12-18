# Write frame for a mutable receiver

[`http_server::Connection::clamp_deadline`](../../../library/http_server.vva)
may write only `self.expires`, including when invoked through a forwarder.
The census appends a private-module probe to a copy of the production server.
Both engines exercise the no-drain, clamp and no-clamp cases. The lawful
forwarder and the twin return the same observations. In the twin the
intermediate helper writes `phase` and then restores it.

The fixture reads the actual direct call operands in the checked IR and
inventories writes to direct receiver places in the selected method and both
forwarding functions. The method and lawful path have zero writes outside
`expires`. The accepted twin has two `replace` intrinsics on `phase`, leaving
one open frame obligation.

Discharge needs a checked write summary bound to the actual callee and the
receiver's origin through each call. The caller can then preserve its fact
about `phase`, and the write-and-restore helper fails the frame despite
restoring the original value.
