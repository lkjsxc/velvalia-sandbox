"""The public documentation catalogue: which repository files become /docs pages."""

# (slug, repository path, navigation title)
SECTIONS = [
    ("Start", [
        ("overview", "README.md", "Overview"),
        ("direction", "docs/direction.md", "Direction"),
        ("status", "docs/status.md", "Status"),
        ("examples", "examples/README.md", "Example programs"),
    ]),
    ("Language and checked IR", [
        ("language", "docs/language.md", "Language reference"),
        ("ir", "docs/ir.md", "Checked IR reference"),
        ("compiler-rules", "docs/compiler-rules.md", "Compiler rules"),
        ("operator-laws", "docs/operator-laws.md", "Operator laws"),
    ]),
    ("Architecture", [
        ("structure", "docs/structure.md", "Structural operations"),
        ("structure-refactors", "docs/structure-refactors.md", "Structural refactors"),
        ("units", "docs/units.md", "Checking units"),
        ("handoff-check", "docs/handoff-check.md", "Handoff checks"),
    ]),
    ("Security and authority", [
        ("runtime-admission", "docs/runtime-admission.md", "Runtime code admission"),
        ("child-image", "docs/child-image.md", "Child images"),
        ("foreign-session", "docs/programs-foreign-session-contract.md", "Foreign sessions"),
        ("effects", "docs/effects-d5.md", "Effects and cancellation"),
    ]),
    ("Real programs and evidence", [
        ("real-programs", "docs/real-programs.md", "Real programs"),
        ("runtime-demands", "docs/runtime-demands.md", "Runtime demands"),
        ("refusal-yield", "docs/refusal-yield.md", "Refusal yield"),
        ("refusal-yield-units", "docs/refusal-yield-units.md", "Refusal yield: units"),
        ("optimization-ledger", "docs/optimization-ledger.md", "Optimization ledger"),
    ]),
]

PAGES = [page for _, pages in SECTIONS for page in pages]
BY_PATH = {path: slug for slug, path, _ in PAGES}
