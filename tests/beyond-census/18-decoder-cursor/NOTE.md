# Decoder cursor law

The staged compiler IR units use the real binary decoder and select the exact
constructor, byte, fixed-word and boolean methods from the entry's checked
call closure. The normal [publication path](../../../docs/units.md#reader-cursor-laws)
checks the methods against the client's source models.

A Rust port of these methods accepts all six behavior and reachability edits.
A successful byte read can skip a following byte, a fixed read can leave the
next offset one byte early, and a malformed boolean can rewind even when its
`None` matches. The 255-only edit exercises the upper end of the byte domain.
Swapping booleans preserves the cursor but changes the payload. The last edit
preserves the behavior and leaves the original role in the unit while routing
all decoder calls to another method. It must fail the selected-entry reachability check.

Removing the nominal seal preserves decoder behavior. Publication must still
refuse the claim because its constructor has no checked membership.
