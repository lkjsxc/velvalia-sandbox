# Formal proof work

Owner: formal-foundations maintainers.

For native refinement, derive the preserved frame and runtime registers from the
entry/exit contract. Prove preservation and keep a real emitted-code clobber
control whenever an epilogue is abstracted. A correct returned register value
alone does not establish a valid physical return.

Keep closed terminal validation distinct from parameterized state refinement;
state the file-to-byte, initial frame/context, ISA and runtime boundaries.
