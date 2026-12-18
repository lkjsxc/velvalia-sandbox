import Lean

/-! Closed proof-source policy (tooling; not a proof module).

    lean --run formal/ProofSourcePolicy.lean MANIFEST
    LEAN_PATH=BUILT lean --run formal/ProofSourcePolicy.lean kernel MODULE... [classical MODULE...]

Each MANIFEST line is `PATH ALLOWED_IMPORT ...`: one proof-source file and the
exact modules it may import (`Init` is always allowed). Exit 0 when every file
conforms, 1 on a policy violation, 2 on a usage or I/O error.

The file is read with Lean's own parser, not a line or regex lexer:

* imports come from `Lean.Parser.parseHeader` and `Lean.Elab.headerToImports`,
  the functions the compiler uses, so whitespace, comments or escapes cannot
  hide an import; `prelude` and `import runtime` refuse;
* every command is parsed with `Lean.Parser.parseCommand` in the builtin and
  `Init` grammar. Any parse error refuses. Command kinds and declaration kinds
  come from a closed allowlist, so syntax, macro, elaborator, notation,
  attribute, initializer and `#eval`-style commands are never admitted. No
  admitted module can extend the grammar, so every later module is parsed with
  exactly the grammar Lean uses for it;
* the parsed tokens are checked: no attribute lists, no syntax quotations or
  name literals, no escaped identifiers, no raw or interpolated strings, no
  braces inside string literals (the only way an interpolated string carries
  code), options from an allowlist only, and no kernel, compiler or proof
  escapes (`sorry`, `native_decide`, `decide +native`, `implemented_by`, ...).
  Comments and doc comments are trivia to the parser and are never tokens.

Trusted: the pinned Lean 4.19.0 parser and core module provenance. The axiom
audit of the built declarations remains a separate phase. -/
open Lean

namespace Vva.ProofSourcePolicy

/-- Top-level command kinds a proof source may contain. -/
def commandKinds : List SyntaxNodeKind :=
  [``Parser.Command.declaration, ``Parser.Command.namespace, ``Parser.Command.section,
   ``Parser.Command.end, ``Parser.Command.open, ``Parser.Command.set_option,
   ``Parser.Command.variable, ``Parser.Command.universe, ``Parser.Command.mutual,
   ``Parser.Command.moduleDoc, ``Parser.Command.printAxioms]

/-- Declaration kinds. `axiom` is absent. -/
def declarationKinds : List SyntaxNodeKind :=
  [``Parser.Command.definition, ``Parser.Command.theorem, ``Parser.Command.abbrev,
   ``Parser.Command.structure, ``Parser.Command.inductive, ``Parser.Command.instance,
   ``Parser.Command.example]

/-- Keyword tokens that refuse wherever they appear. -/
def forbiddenAtoms : List String :=
  ["sorry", "admit", "axiom", "unsafe", "partial", "native_decide", "implemented_by", "extern",
   "export", "attribute", "@[", "macro", "macro_rules", "syntax", "elab", "elab_rules",
   "notation", "infix", "infixl", "infixr", "prefix", "postfix", "declare_syntax_cat",
   "binder_predicate", "initialize", "builtin_initialize", "run_cmd", "run_elab", "run_meta",
   "run_tac", "by_elab", "dbg_trace", "import", "prelude"]

/-- Identifier components that refuse. `admit` is an ordinary definition name
in `Scalar`; its tactic keyword is refused as an atom above, and any `sorryAx`
it produced would also fail the warning-as-error build and the audit. -/
def forbiddenNames : List String :=
  ["sorry", "sorryAx", "native_decide", "implemented_by", "extern", "unsafe",
   "ofReduceBool", "ofReduceNat", "reduceBool", "reduceNat", "trustCompiler", "skipKernelTC",
   "nativeDecide",
   "partial", "export", "macro", "syntax", "elab", "notation", "initialize", "run_cmd",
   "run_tac", "dbg_trace"]

/-- Options a proof source may set; nothing else (e.g. `debug.skipKernelTC`). -/
def allowedOptions : List Name := [`maxRecDepth, `maxHeartbeats]

structure Ctx where
  path : String
  map : FileMap

abbrev M := StateT (Array String) IO

def report (c : Ctx) (pos? : Option String.Pos) (msg : String) : M Unit := do
  let loc := match pos? with
    | some p => let q := c.map.toPosition p; s!"{q.line}:{q.column + 1}"
    | none => "?"
  modify (·.push s!"{c.path}:{loc}: {msg}")

def nameComponents : Name → List String
  | .str p s => s :: nameComponents p
  | .num p _ => nameComponents p
  | .anonymous => []

/-- Flattened tokens of a command, in source order, outside doc comments. -/
inductive Tok where
  | atom (pos : Option String.Pos) (val : String)
  | ident (pos : Option String.Pos) (raw : String) (val : Name)
  deriving Inhabited

partial def tokens (stx : Syntax) : M (Array Tok) := do
  let rec go (acc : Array Tok) : Syntax → Array Tok
    | .node _ kind args =>
      if kind == ``Parser.Command.docComment || kind == ``Parser.Command.moduleDoc then acc
      else args.foldl go acc
    | .atom info val => acc.push (.atom info.getPos? val)
    | .ident info raw val _ => acc.push (.ident info.getPos? raw.toString val)
    | .missing => acc
  return go #[] stx

partial def checkNodes (c : Ctx) : Syntax → M Unit
  | stx@(.node _ kind args) => do
    if kind == ``Parser.Command.docComment || kind == ``Parser.Command.moduleDoc then return
    if kind == ``Parser.Term.attributes then report c stx.getPos? "attribute list"
    if kind == interpolatedStrKind then report c stx.getPos? "interpolated string"
    if kind == nameLitKind then report c stx.getPos? "name literal"
    if kind == ``Parser.Command.declaration then
      match args[1]? with
      | some d =>
        unless declarationKinds.contains d.getKind do
          report c d.getPos? s!"declaration kind {d.getKind} outside the allowlist"
      | none => report c stx.getPos? "malformed declaration"
    if kind == strLitKind then
      match args[0]? with
      | some (Syntax.atom _ val) =>
        if val.startsWith "r" then report c stx.getPos? "raw string literal"
        if val.contains '{' then report c stx.getPos? "brace inside a string literal"
      | _ => report c stx.getPos? "malformed string literal"
    for a in args do checkNodes c a
  | _ => pure ()

def checkTokens (c : Ctx) (toks : Array Tok) : M Unit := do
  for i in [0:toks.size] do
    match toks[i]! with
    | Tok.atom pos val =>
      if val == "set_option" then
        match toks[i+1]? with
        | some (Tok.ident _ _ opt) =>
          unless allowedOptions.contains opt do report c pos s!"option {opt} outside the allowlist"
        | _ => report c pos "malformed set_option"
      else if forbiddenAtoms.contains val then report c pos s!"forbidden token `{val}`"
      else if val.startsWith "`" then report c pos "syntax quotation or name literal"
      else if val.startsWith "#" && val != "#print" && val != "#[" then
        report c pos s!"forbidden command `{val}`"
    | Tok.ident pos raw val =>
      if raw.contains '«' || raw.contains '»' then report c pos s!"escaped identifier {raw}"
      -- `decide +native`, `-native` or `native := ...` configure native
      -- evaluation; a local variable named `native` (LowerMachine) does not.
      if val == `native then
        let before := match toks[i-1]? with | some (Tok.atom _ v) => i > 0 && (v == "+" || v == "-") | _ => false
        let after := match toks[i+1]? with | some (Tok.atom _ v) => v == ":=" | _ => false
        if before || after then report c pos "native evaluation configuration"
      for part in nameComponents val do
        if forbiddenNames.contains part then report c pos s!"forbidden identifier `{part}` in {raw}"

/-- Structure of one command: an allowlisted kind; `mutual` blocks of
declarations; `open ... in` / `set_option ... in` prefixes of a checked command. -/
partial def checkShape (c : Ctx) (stx : Syntax) : M Unit := do
  let kind := stx.getKind
  if kind == ``Parser.Command.mutual then
    for d in stx[1].getArgs do
      unless d.getKind == ``Parser.Command.declaration do
        report c d.getPos? s!"command kind {d.getKind} inside mutual"
  else if kind == ``Parser.Command.in then
    unless [``Parser.Command.open, ``Parser.Command.set_option].contains stx[0].getKind do
      report c stx.getPos? s!"command kind {stx[0].getKind} before `in`"
    checkShape c stx[2]
  else if !commandKinds.contains kind then
    report c stx.getPos? s!"command kind {kind} outside the allowlist"

def checkCommand (c : Ctx) (stx : Syntax) : M Unit := do
  checkShape c stx
  checkNodes c stx
  checkTokens c (← tokens stx)

def checkFile (env : Environment) (path : String) (allowed : List Name) : M Unit := do
  let input ← IO.FS.readFile path
  let ictx := Parser.mkInputContext input path
  let c : Ctx := ⟨path, ictx.fileMap⟩
  let (header, mps, msgs) ← Parser.parseHeader ictx
  if !header[0].isNone then report c header.getPos? "prelude header"
  let imports := Elab.headerToImports header
  let mut seen : List Name := []
  for imp in imports do
    if imp.runtimeOnly then report c none s!"runtime import {imp.module}"
    if imp.module != `Init && seen.contains imp.module then
      report c none s!"duplicate import {imp.module}"
    seen := imp.module :: seen
    unless imp.module == `Init || allowed.contains imp.module do
      report c none s!"import {imp.module} outside the pinned closure"
  let pmctx : Parser.ParserModuleContext := { env, options := {} }
  let mut mps := mps
  let mut msgs := msgs
  repeat
    let (cmd, mps', msgs') := Parser.parseCommand ictx pmctx mps msgs
    mps := mps'
    msgs := msgs'
    -- `isTerminalCommand` also holds for a mid-file `import` and for `#exit`,
    -- after which Lean stops reading; only the end of input conforms.
    if cmd.getKind == ``Parser.Command.eoi then break
    checkCommand c cmd
    if Parser.isTerminalCommand cmd then break
  for m in msgs.toList do
    if m.severity == .error then
      report c (some (ictx.fileMap.ofPosition m.pos)) s!"parse error: {← m.data.toString}"

def run (manifest : String) : IO UInt32 := do
  let some root := (← IO.appDir).parent | throw (IO.userError "cannot locate the Lean sysroot")
  initSearchPath root
  let env ← importModules #[{ module := `Init }] {} (loadExts := true)
  let lines := (← IO.FS.readFile manifest).splitOn "\n" |>.filter (· ≠ "")
  if lines.isEmpty then throw (IO.userError "empty manifest")
  let mut problems : Array String := #[]
  for line in lines do
    let path :: allowed := line.splitOn " " | throw (IO.userError "malformed manifest line")
    if path.isEmpty || allowed.any (·.isEmpty) then throw (IO.userError s!"malformed manifest line: {line}")
    let ((), found) ← (checkFile env path (allowed.map String.toName)).run #[]
    problems := problems ++ found
  for p in problems do IO.eprintln s!"proof-source policy: {p}"
  if problems.isEmpty then
    IO.println s!"proof-source policy: {lines.length} files conform"
    return 0
  return 1

/-! ## Kernel declaration sweep

After the build, every declaration of every listed module, referenced by an
audited result or not, must be safe (not `unsafe` or `partial`), must not be an
axiom, and may depend only on `propext` and `Quot.sound` (strict modules) or
additionally `Classical.choice` (modules listed after the word `classical`). This is
read from the compiled environment, not from source text or printed output. -/

def strictAxioms : List Name := [``propext, ``Quot.sound]
def classicalAxioms : List Name := [``propext, ``Quot.sound, ``Classical.choice]

def axiomsOf (env : Environment) (c : Name) : Array Name :=
  ((CollectAxioms.collect c).run env |>.run {}).2.axioms

def sweep (args : List String) : IO UInt32 := do
  let some root := (← IO.appDir).parent | throw (IO.userError "cannot locate the Lean sysroot")
  initSearchPath root
  let mut strict : List Name := []
  let mut classical : List Name := []
  let mut mode := "strict"
  for a in args do
    if a == "classical" then mode := "classical"
    else if a == "strict" then mode := "strict"
    else if mode == "strict" then strict := strict ++ [a.toName]
    else classical := classical ++ [a.toName]
  let modules := strict ++ classical
  if modules.isEmpty then throw (IO.userError "no modules to sweep")
  let env ← importModules (modules.map ({ module := · })).toArray {} (loadExts := true)
  let mut problems : Array String := #[]
  let mut count := 0
  for m in modules do
    let some idx := env.header.moduleNames.idxOf? m | throw (IO.userError s!"module {m} not loaded")
    let allowed := if strict.contains m then strictAxioms else classicalAxioms
    for c in env.header.moduleData[idx]!.constNames do
      count := count + 1
      let some info := env.find? c | problems := problems.push s!"{m}: {c} missing"
      -- Code-generator artifacts (`_cstage1`, `_spec_N`, `_unsafe_rec`, ...)
      -- are unsafe or partial with internal names; the kernel forbids every
      -- safe declaration to use them. Source cannot create other unsafe or
      -- partial declarations (the policy refuses those keywords and
      -- attributes), and any such declaration still refuses here.
      if (info.isUnsafe || info.isPartial) && c.isInternal then continue
      if info.isUnsafe then problems := problems.push s!"{m}: unsafe declaration {c}"
      if info.isPartial then problems := problems.push s!"{m}: partial declaration {c}"
      if let .axiomInfo _ := info then problems := problems.push s!"{m}: axiom {c}"
      for ax in axiomsOf env c do
        unless allowed.contains ax do problems := problems.push s!"{m}: {c} depends on {ax}"
  for p in problems do IO.eprintln s!"kernel sweep: {p}"
  if problems.isEmpty then
    IO.println s!"kernel sweep: {count} declarations in {modules.length} modules; axioms within the allowlists"
    return 0
  return 1

end Vva.ProofSourcePolicy

def main (args : List String) : IO UInt32 := do
  try
    match args with
    | "kernel" :: modules => Vva.ProofSourcePolicy.sweep modules
    | [manifest] => Vva.ProofSourcePolicy.run manifest
    | _ =>
      IO.eprintln "usage: lean --run formal/ProofSourcePolicy.lean MANIFEST | kernel MODULE... [classical MODULE...]"
      return (2 : UInt32)
  catch e =>
    IO.eprintln s!"proof-source policy: {e}"
    return (2 : UInt32)
