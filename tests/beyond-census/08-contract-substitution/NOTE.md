# Contract substitution in trait implementations

The unchanged trait promises `result <= len`. Returning `len` or dividing it by
two satisfies the inherited clause. Adding eight fails the source proof at
the implementation's return, including when its client uses dynamic dispatch.
The other twins change a declaration and fail the contract identity check.
Rust accepts all three implementations with the specification attributes removed.
