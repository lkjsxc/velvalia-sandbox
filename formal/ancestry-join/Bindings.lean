import AncestryJoinSound

/-!
# Ancestry join file binding

An independent decoder for the closed `ANCESTRY_JOIN_1` packet grammar
(blueprint Section 9.1) and a binder that ties every decoded packet to the
complete quoted canonical IR of the same program.

Scope is the whole file. A file is *supported* only if every row is in the
canonical writer grammar (`src/ir_text.vva` `write`) restricted to the
Slice 1 fragment, checked for every function, including functions without
joins; any other file is `irRefused`. Every structured `if` join of a
supported file is a *supported site*, and the capture must cover all of them.
The fragment:

* rows: the `velvalia-ir 1` header, `source` metadata rows before all types
  and functions, `type`, `fn`, `local`, instruction rows and `endfn`, plus
  blank and full-line `#` comment rows (the production reader skips both);
* types: `unit`, `bool`, `char`, `f32`, `f64`, `int 8|16|32|64|128
  signed|unsigned`, `ref mut|shared T` and `struct copy|move` with fields;
  every type reference must name a table entry;
* instructions: `int`, `float`, `unit`, `unary`, `binary`, `read`, `assign`,
  `borrow`, `drop`, `drop-if`, `struct`, `if`, `else`, `end` and `return`,
  with exact operand counts, canonical numbers, local operands in range and
  places whose `deref`/`field` projections follow the declared types.

Calls (`call`, `invoke`, `dyn-call`, `bind`, `dyn-bind`), loops and their
exits, enums, tags, arrays, slices, views, heap and host types, intrinsics,
text, traps, specifications, authority, return contracts, destructors and
witnesses, and every unknown row or instruction name refuse the file. The
reader checks grammar, references and declared place types; it is not the
production checker and does not establish typing or flow facts beyond these.

The binder then requires:

* the packet context equals the context derived here from the IR's own
  type and local tables (`contextOf`), not one the producer chose;
* the packet sites, in order, equal the complete census of structured `if`
  joins of every function (`census`);
* every packet passes `validateJoin`;
* a join whose predecessor edge is another join's `end` consumes that
  join's validated candidate exactly.

`bind_joins_sound` exports the conditional representation-preservation
theorem for every bound packet. It does not claim that production execution
produced the packets: file I/O and source-to-snapshot capture remain an
explicit bridge until proved.
-/

namespace Vva.AncestryJoin

/-! ## Tokens -/

abbrev Token := List Char

def isSpace (c : Char) : Bool := c == ' ' || c == '\t' || c == '\r' || c == '\n'

def flushToken (cur : Token) (acc : List Token) : List Token :=
  if cur.isEmpty then acc else cur.reverse :: acc

inductive TokState where
  | plain
  | quoted
  | escape
  | closed

/-- Whitespace-separated tokens. A token opened by a double quote runs to the
    next unescaped double quote (a backslash takes the following character
    with it), so IR names such as `"&mut u8"` stay whole; the closing quote
    must be followed by whitespace or the end of the row. Escapes themselves
    are validated by `quotedToken`. -/
def tokenizeAux : List Char → Token → TokState → List Token → Option (List Token)
  | [], cur, .plain, acc => some (flushToken cur acc).reverse
  | [], cur, .closed, acc => some (flushToken cur acc).reverse
  | [], _, .quoted, _ => none
  | [], _, .escape, _ => none
  | c :: cs, cur, .quoted, acc =>
      if c == '"' then tokenizeAux cs (c :: cur) .closed acc
      else if c == '\\' then tokenizeAux cs (c :: cur) .escape acc
      else tokenizeAux cs (c :: cur) .quoted acc
  | c :: cs, cur, .escape, acc => tokenizeAux cs (c :: cur) .quoted acc
  | c :: cs, cur, .closed, acc =>
      if isSpace c then tokenizeAux cs [] .plain (flushToken cur acc) else none
  | c :: cs, cur, .plain, acc =>
      if isSpace c then tokenizeAux cs [] .plain (flushToken cur acc)
      else if c == '"' then
        (if cur.isEmpty then tokenizeAux cs [c] .quoted acc else none)
      else tokenizeAux cs (c :: cur) .plain acc

def tokenize (row : String) : Option (List Token) := tokenizeAux row.toList [] .plain []

def isComment (row : String) : Bool :=
  match row.toList with
  | '#' :: _ => true
  | _ => false

def tok (s : String) : Token := s.toList

/-! ## Packet grammar -/

abbrev Parser (α : Type) := List Token → Option (α × List Token)

def digitsValue : List Char → Nat → Option Nat
  | [], acc => some acc
  | c :: cs, acc =>
      if 48 ≤ c.toNat && c.toNat ≤ 57 then digitsValue cs (acc * 10 + (c.toNat - 48))
      else none

/-- Canonical unsigned decimal: `0`, or a nonzero digit followed by digits. -/
def natToken : Token → Option Nat
  | [] => none
  | [c] => digitsValue [c] 0
  | c :: d :: ds => if c == '0' then none else digitsValue (c :: d :: ds) 0

def pNat : Parser Nat
  | t :: ts => (natToken t).map (fun n => (n, ts))
  | [] => none

def pTag (tag : String) : Parser Unit
  | t :: ts => if t == tok tag then some ((), ts) else none
  | [] => none

def pBool : Parser Bool
  | t :: ts => if t == tok "0" then some (false, ts)
      else if t == tok "1" then some (true, ts) else none
  | [] => none

def pListN {α : Type} (elem : Parser α) : Nat → Parser (List α)
  | 0, ts => some ([], ts)
  | n + 1, ts => do
      let (x, ts) ← elem ts
      let (xs, ts) ← pListN elem n ts
      pure (x :: xs, ts)

def pList {α : Type} (elem : Parser α) : Parser (List α) := fun ts => do
  let (n, ts) ← pNat ts
  pListN elem n ts

def pPlace : Parser Place := fun ts => do
  let ((), ts) ← pTag "P" ts
  let (localId, ts) ← pNat ts
  let (fields, ts) ← pList pNat ts
  pure ({ localId, fields }, ts)

def pBound : Parser SourceBound := fun ts => do
  let ((), ts) ← pTag "B" ts
  let (origin, ts) ← pPlace ts
  let (exact, ts) ← pBool ts
  pure ({ origin, exact }, ts)

def pRetired : Parser (Option RetiredLoan)
  | t :: ts =>
      if t == tok "N" then some (none, ts)
      else if t == tok "R" then do
        let (instruction, ts) ← pNat ts
        let (sources, ts) ← pList pBound ts
        let (mutable, ts) ← pBool ts
        pure (some { instruction, sources, mutable }, ts)
      else none
  | [] => none

def pKey : Parser ParentKey := fun ts => do
  let ((), ts) ← pTag "K" ts
  let (holder, ts) ← pPlace ts
  let (retired, ts) ← pRetired ts
  pure ({ holder, retired }, ts)

def pParent : Parser Parent := fun ts => do
  let ((), ts) ← pTag "Q" ts
  let (key, ts) ← pKey ts
  let (definite, ts) ← pBool ts
  let (only, ts) ← pList pBound ts
  pure ({ key, definite, only }, ts)

def pLoan : Parser Loan := fun ts => do
  let ((), ts) ← pTag "L" ts
  let (holder, ts) ← pPlace ts
  let (sources, ts) ← pList pBound ts
  let (mutable, ts) ← pBool ts
  let (parents, ts) ← pList pParent ts
  pure ({ holder, sources, mutable, parents }, ts)

def pState : Parser AState := fun ts => do
  let ((), ts) ← pTag "S" ts
  let (reachable, ts) ← pBool ts
  let (loans, ts) ← pList pLoan ts
  let (active, ts) ← pList pPlace ts
  let (absentReferences, ts) ← pList pPlace ts
  pure ({ reachable, loans, active, absentReferences }, ts)

def pDecl : Parser HolderDecl := fun ts => do
  let ((), ts) ← pTag "D" ts
  let (holder, ts) ← pPlace ts
  let (mutable, ts) ← pBool ts
  pure ({ holder, mutable }, ts)

def pContext : Parser Context := fun ts => do
  let ((), ts) ← pTag "G" ts
  let (holders, ts) ← pList pDecl ts
  let (origins, ts) ← pList pPlace ts
  pure ({ holders, origins }, ts)

def pSite : Parser JoinSite := fun ts => do
  let ((), ts) ← pTag "J" ts
  let (functionIndex, ts) ← pNat ts
  let (instructionIndex, ts) ← pNat ts
  let (leftEdge, ts) ← pNat ts
  let (rightEdge, ts) ← pNat ts
  pure ({ functionIndex, instructionIndex, leftEdge, rightEdge }, ts)

structure Packet where
  context : Context
  input : JoinInput
  cert : JoinCertificate
  deriving DecidableEq, Repr

/-- `ANCESTRY_JOIN_1 context site state state site state END`: actual left,
    actual right, candidate; the first site is the input's, the second the
    certificate's. -/
def pPacket : Parser Packet := fun ts => do
  let ((), ts) ← pTag "ANCESTRY_JOIN_1" ts
  let (context, ts) ← pContext ts
  let (site, ts) ← pSite ts
  let (left, ts) ← pState ts
  let (right, ts) ← pState ts
  let (certSite, ts) ← pSite ts
  let (candidate, ts) ← pState ts
  let ((), ts) ← pTag "END" ts
  pure ({ context, input := { site, left, right },
          cert := { site := certSite, candidate } }, ts)

def pPackets : Nat → List Token → Option (List Packet)
  | _, [] => some []
  | 0, _ :: _ => none
  | n + 1, ts => do
      let (pk, ts) ← pPacket ts
      let pks ← pPackets n ts
      pure (pk :: pks)

def rowTokens : List String → Option (List Token)
  | [] => some []
  | row :: rows =>
      if isComment row then rowTokens rows
      else do
        let ts ← tokenize row
        let rest ← rowTokens rows
        pure (ts ++ rest)

/-- Decode a complete capture: one or more packets, every token consumed.
    Full-line `#` comments are annotations, not data. -/
def decodeCapture (rows : List String) : Option (List Packet) := do
  let ts ← rowTokens rows
  let pks ← pPackets ts.length ts
  if pks.isEmpty then none else some pks

/-! ## Reference encoder (the exact schema Astra's capture must emit) -/

def eNat (n : Nat) : List String := [toString n]
def eBool (b : Bool) : List String := [if b then "1" else "0"]
def eList {α : Type} (f : α → List String) (xs : List α) : List String :=
  toString xs.length :: xs.flatMap f
def ePlace (x : Place) : List String := "P" :: eNat x.localId ++ eList eNat x.fields
def eBound (b : SourceBound) : List String := "B" :: ePlace b.origin ++ eBool b.exact
def eRetired : Option RetiredLoan → List String
  | none => ["N"]
  | some r => "R" :: eNat r.instruction ++ eList eBound r.sources ++ eBool r.mutable
def eKey (k : ParentKey) : List String := "K" :: ePlace k.holder ++ eRetired k.retired
def eParent (p : Parent) : List String :=
  "Q" :: eKey p.key ++ eBool p.definite ++ eList eBound p.only
def eLoan (l : Loan) : List String :=
  "L" :: ePlace l.holder ++ eList eBound l.sources ++ eBool l.mutable ++ eList eParent l.parents
def eState (a : AState) : List String :=
  "S" :: eBool a.reachable ++ eList eLoan a.loans ++ eList ePlace a.active ++
    eList ePlace a.absentReferences
def eDecl (d : HolderDecl) : List String := "D" :: ePlace d.holder ++ eBool d.mutable
def eContext (g : Context) : List String :=
  "G" :: eList eDecl g.holders ++ eList ePlace g.origins
def eSite (s : JoinSite) : List String :=
  ["J", toString s.functionIndex, toString s.instructionIndex, toString s.leftEdge,
   toString s.rightEdge]
def encodePacket (pk : Packet) : String :=
  " ".intercalate ("ANCESTRY_JOIN_1" :: eContext pk.context ++ eSite pk.input.site ++
    eState pk.input.left ++ eState pk.input.right ++ eSite pk.cert.site ++
    eState pk.cert.candidate ++ ["END"])

/-! ## Canonical IR reader (fail-closed Slice 1 eligibility) -/

/-- Rust `char::is_control` (general category Cc), used by the IR writer. -/
def isControl (n : Nat) : Bool := n < 32 || (127 ≤ n && n ≤ 159)

def hexLower (c : Char) : Option Nat :=
  if 48 ≤ c.toNat && c.toNat ≤ 57 then some (c.toNat - 48)
  else if 97 ≤ c.toNat && c.toNat ≤ 102 then some (c.toNat - 87)
  else none

inductive QState where
  | normal
  | escape
  | hex (left : Nat) (acc : Nat)

/-- The body of a string produced by the writer's `quoted`
    (`src/ir_text.vva`): `"` and `\` escaped, `\n`, `\r`, `\t`, every other
    control character as `\u` with four lowercase hex digits, everything else
    literal. Escapes the production reader also accepts but the writer never
    emits (`\/`, `\b`, `\f`, uppercase or non-control `\u`) refuse. -/
def canonicalBody : List Char → QState → Bool
  | [], .normal => true
  | [], .escape => false
  | [], .hex _ _ => false
  | c :: cs, .normal =>
      if c == '\\' then canonicalBody cs .escape
      else c != '"' && !isControl c.toNat && canonicalBody cs .normal
  | c :: cs, .escape =>
      if c == '"' || c == '\\' || c == 'n' || c == 'r' || c == 't' then canonicalBody cs .normal
      else if c == 'u' then canonicalBody cs (.hex 4 0)
      else false
  | c :: cs, .hex left acc =>
      match hexLower c, left with
      | some d, 1 =>
          let v := acc * 16 + d
          isControl v && v != 9 && v != 10 && v != 13 && canonicalBody cs .normal
      | some d, n + 2 => canonicalBody cs (.hex (n + 1) (acc * 16 + d))
      | _, _ => false

/-- One complete canonical quoted string token. -/
def quotedToken : Token → Bool
  | '"' :: rest =>
      match rest.reverse with
      | '"' :: body => canonicalBody body.reverse .normal
      | _ => false
  | _ => false

/-- Canonical `i64` decimal as written by the writer: no sign for
    nonnegative values, no leading zeros, no `-0`, within range. -/
def intToken : Token → Bool
  | '-' :: ds =>
      match natToken ds with
      | some n => 0 < n && n ≤ 9223372036854775808
      | none => false
  | ds =>
      match natToken ds with
      | some n => n < 9223372036854775808
      | none => false

def splitFirst (sep : Char) : List Char → List Char → Option (List Char × List Char)
  | [], _ => none
  | c :: cs, acc => if c == sep then some (acc.reverse, cs) else splitFirst sep cs (c :: acc)

def lineColumnOK (t : List Char) : Bool :=
  match splitFirst ':' t [] with
  | some (l, c) => (natToken l).isSome && (natToken c).isSome
  | none => false

/-- `@[file/]line:column`, canonical numbers; a file index must name one of
    the `source` rows read so far (all of which precede every function). -/
def locationOK (sources : Nat) : Token → Bool
  | '@' :: rest =>
      match splitFirst '/' rest [] with
      | some (f, lc) =>
          (match natToken f with
           | some n => decide (n < sources)
           | none => false) && lineColumnOK lc
      | none => lineColumnOK rest
  | _ => false

inductive TypeDef where
  | scalar
  | ref (mutable : Bool) (target : Nat)
  | struct (fields : List Nat)
  deriving DecidableEq, Repr

def structFields : List Token → Option (List Nat)
  | [] => some []
  | name :: ty :: rest =>
      if quotedToken name then do
        let n ← natToken ty
        let ns ← structFields rest
        pure (n :: ns)
      else none
  | [_] => none

def intWidth (t : Token) : Bool :=
  t == tok "8" || t == tok "16" || t == tok "32" || t == tok "64" || t == tok "128"

/-- The supported type shapes (after `type "name"`). Every other production
    shape (enums, sealed or must-consume structs, arrays, slices, vectors,
    boxes, cells, guards, strings, functions, `dyn` and host types) and every
    unknown shape refuses the file. -/
def typeDef : List Token → Option TypeDef
  | [] => none
  | k :: rest =>
      if k == tok "struct" then
        match rest with
        | mode :: fields =>
            if mode == tok "copy" || mode == tok "move" then (structFields fields).map .struct
            else none
        | [] => none
      else
        match rest with
        | [] =>
            if k == tok "unit" || k == tok "bool" || k == tok "char" || k == tok "f32" ||
                k == tok "f64" then some .scalar
            else none
        | [a, b] =>
            if k == tok "int" && intWidth a && (b == tok "signed" || b == tok "unsigned") then
              some .scalar
            else if k == tok "ref" && (a == tok "mut" || a == tok "shared") then
              (natToken b).map (TypeDef.ref (a == tok "mut"))
            else none
        | _ => none

inductive Proj where
  | deref
  | field (index : Nat)
  deriving DecidableEq, Repr

structure RawPlace where
  root : Nat
  projs : List Proj
  deriving DecidableEq, Repr

/-- `deref` and `field j` projections; `index` and `variant` refuse. -/
def irProjs : List Token → Option (List Proj)
  | [] => some []
  | t :: ts =>
      if t == tok "deref" then (irProjs ts).map (Proj.deref :: ·)
      else if t == tok "field" then
        match ts with
        | n :: ts' => do
            let j ← natToken n
            let ps ← irProjs ts'
            pure (.field j :: ps)
        | [] => none
      else none

def irPlace : List Token → Option RawPlace
  | root :: projs => do
      let r ← natToken root
      let ps ← irProjs projs
      pure { root := r, projs := ps }
  | [] => none

/-- The supported instructions with their operands. -/
inductive IROp where
  | value (dst : Nat)
  | unary (dst src : Nat)
  | binary (dst left right : Nat)
  | read (dst : Nat) (place : RawPlace)
  | assign (src : Nat) (place : RawPlace)
  | borrow (dst : Nat) (place : RawPlace)
  | drop (place : RawPlace)
  | struct (dst : Nat) (fields : List Nat)
  | ifOp (condition : Nat)
  | elseOp
  | endOp
  | ret (src : Nat)
  deriving DecidableEq, Repr

def unaryOps : List String := ["\"-\"", "\"!\""]
def binaryOps : List String :=
  ["\"+\"", "\"-\"", "\"*\"", "\"/\"", "\"%\"", "\"&\"", "\"|\"", "\"^\"", "\"<<\"",
   "\">>\"", "\"==\"", "\"!=\"", "\"<\"", "\"<=\"", "\">\"", "\">=\"", "\"&&\"",
   "\"||\"", "\"wrapping_add\"", "\"wrapping_sub\"", "\"wrapping_mul\""]

def memTok (t : Token) (names : List String) : Bool := names.any (fun n => t == tok n)

/-- One instruction after its location, in the writer's exact operand form.
    Any other instruction name (including `call`, `invoke`, `dyn-call`,
    `bind`, `dyn-bind`, `loop`, `break`, `continue`, `break-to`,
    `continue-to`, `intrinsic`, `text`, `trap`, tags and variants) and any
    unknown name refuses: nothing is folded into a catch-all. -/
def irOp : List Token → Option IROp
  | [] => none
  | k :: args =>
      if k == tok "int" then
        match args with
        | [d, v] => if intToken v then (natToken d).map .value else none
        | _ => none
      else if k == tok "float" then
        match args with
        | [d, b] =>
            match natToken b with
            | some n => if n < 18446744073709551616 then (natToken d).map .value else none
            | none => none
        | _ => none
      else if k == tok "unit" then
        match args with
        | [d] => (natToken d).map .value
        | _ => none
      else if k == tok "unary" then
        match args with
        | [d, o, s] => if memTok o unaryOps then do
              let d ← natToken d
              let s ← natToken s
              pure (.unary d s)
            else none
        | _ => none
      else if k == tok "binary" then
        match args with
        | [d, o, l, r] => if memTok o binaryOps then do
              let d ← natToken d
              let l ← natToken l
              let r ← natToken r
              pure (.binary d l r)
            else none
        | _ => none
      else if k == tok "read" then
        match args with
        | d :: m :: pl => if m == tok "move" || m == tok "copy" then do
              let d ← natToken d
              let pl ← irPlace pl
              pure (.read d pl)
            else none
        | _ => none
      else if k == tok "assign" then
        match args with
        | s :: pl => do
            let s ← natToken s
            let pl ← irPlace pl
            pure (.assign s pl)
        | [] => none
      else if k == tok "borrow" then
        match args with
        | d :: m :: pl => if m == tok "mut" || m == tok "shared" then do
              let d ← natToken d
              let pl ← irPlace pl
              pure (.borrow d pl)
            else none
        | _ => none
      else if k == tok "drop" || k == tok "drop-if" then (irPlace args).map .drop
      else if k == tok "struct" then
        match args with
        | d :: fs => do
            let d ← natToken d
            let fs ← fs.mapM natToken
            pure (.struct d fs)
        | [] => none
      else if k == tok "if" then
        match args with
        | [c] => (natToken c).map .ifOp
        | _ => none
      else if k == tok "else" then (if args.isEmpty then some .elseOp else none)
      else if k == tok "end" then (if args.isEmpty then some .endOp else none)
      else if k == tok "return" then
        match args with
        | [s] => (natToken s).map .ret
        | _ => none
      else none

structure IRFun where
  params : Nat
  result : Nat
  locals : List Nat
  ops : List IROp
  deriving DecidableEq, Repr

structure IRProg where
  sources : Nat
  types : List TypeDef
  funs : List IRFun
  deriving DecidableEq, Repr

/-- Reader state: `source` count, whether a type or function row was read,
    types so far, finished functions, open function. -/
structure IRAcc where
  sources : Nat
  started : Bool
  types : List TypeDef
  funs : List IRFun
  current : Option IRFun

/-- `fn` flags: none, or `file N` naming a nonzero `source` row (the writer
    omits `file 0`). `from`, `test` and every other flag refuse. -/
def fnFlagsOK (sources : Nat) : List Token → Bool
  | [] => true
  | [k, n] =>
      k == tok "file" &&
        match natToken n with
        | some i => 0 < i && i < sources
        | none => false
  | _ => false

/-- One row, in the writer's order: `source` rows, then types, then
    functions (`local` rows before instructions). Every other row
    (`seal-members`, `destructor`, `witness`, enum or `dyn` bodies,
    `requires`, `ensures`, `authority`, `return-leaf`, ...) refuses. -/
def irRow (acc : IRAcc) : List Token → Option IRAcc
  | [] => some acc
  | t :: rest =>
      match acc.current with
      | none =>
          if t == tok "source" then
            match rest with
            | [name] =>
                if quotedToken name && !acc.started then some { acc with sources := acc.sources + 1 }
                else none
            | _ => none
          else if t == tok "type" then
            match rest with
            | name :: body =>
                if quotedToken name && acc.funs.isEmpty then
                  (typeDef body).map (fun d => { acc with started := true, types := acc.types ++ [d] })
                else none
            | [] => none
          else if t == tok "fn" then
            match rest with
            | name :: ps :: res :: flags =>
                if quotedToken name && fnFlagsOK acc.sources flags then do
                  let params ← natToken ps
                  let result ← natToken res
                  pure { acc with started := true,
                                  current := some { params, result, locals := [], ops := [] } }
                else none
            | _ => none
          else none
      | some f =>
          if t == tok "local" then
            match rest with
            | [name, ty, m] =>
                if quotedToken name && f.ops.isEmpty && (m == tok "mut" || m == tok "let") then
                  (natToken ty).map (fun n =>
                    { acc with current := some { f with locals := f.locals ++ [n] } })
                else none
            | _ => none
          else if t == tok "endfn" then
            (if rest.isEmpty then some { acc with funs := acc.funs ++ [f], current := none }
             else none)
          else if locationOK acc.sources t then
            (irOp rest).map (fun op => { acc with current := some { f with ops := f.ops ++ [op] } })
          else none

def irRows (acc : IRAcc) : List String → Option IRAcc
  | [] => some acc
  | row :: rows =>
      if isComment row then irRows acc rows
      else do
        let ts ← tokenize row
        let acc ← irRow acc ts
        irRows acc rows

/-- Read the complete quoted canonical file, keeping numeric function order. -/
def readIR : List String → Option IRProg
  | header :: rows =>
      if header == "velvalia-ir 1" then do
        let acc ← irRows { sources := 0, started := false, types := [], funs := [],
                           current := none } rows
        if acc.current.isSome then none
        else some { sources := acc.sources, types := acc.types, funs := acc.funs }
      else none
  | [] => none

/-- Supported typed addresses below one place: scalar leaves and struct
    prefixes are origins; reference leaves are holders. -/
def placesOf (types : List TypeDef) : Nat → Place → Nat → Option (List HolderDecl × List Place)
  | 0, _, _ => none
  | fuel + 1, place, ty =>
      match types[ty]? with
      | some .scalar => some ([], [place])
      | some (.ref m _) => some ([{ holder := place, mutable := m }], [])
      | some (.struct fs) => do
          let parts ← ((List.range fs.length).zip fs).mapM (fun (j, fty) =>
            placesOf types fuel { place with fields := place.fields ++ [j] } fty)
          pure (parts.flatMap Prod.fst, place :: parts.flatMap Prod.snd)
      | none => none

/-- The context of one function, derived from the IR's own tables in local
    order (holders and origins each in local order, struct fields depth-first). -/
def contextOf (prog : IRProg) (f : Nat) : Option Context := do
  let fn ← prog.funs[f]?
  let parts ← ((List.range fn.locals.length).zip fn.locals).mapM (fun (i, ty) =>
    placesOf prog.types (prog.types.length + 1) { localId := i, fields := [] } ty)
  pure { holders := parts.flatMap Prod.fst, origins := parts.flatMap Prod.snd }

/-- Structured `if` joins of one function in `end` order. The left edge is the
    current predecessor's last instruction (`end - 1`); the right edge is the
    saved then-branch's last instruction (`else - 1`), or the `if` itself when
    there is no `else`. Unbalanced `if`/`else`/`end` refuses. -/
def censusOps (f : Nat) : Nat → List (Nat × Option Nat) → List IROp → Option (List JoinSite)
  | _, stack, [] => if stack.isEmpty then some [] else none
  | pc, stack, .ifOp _ :: ops => censusOps f (pc + 1) ((pc, none) :: stack) ops
  | pc, stack, .elseOp :: ops =>
      match stack with
      | (i, none) :: rest => censusOps f (pc + 1) ((i, some pc) :: rest) ops
      | _ => none
  | pc, stack, .endOp :: ops =>
      match stack with
      | (i, e) :: rest => do
          let sites ← censusOps f (pc + 1) rest ops
          pure ({ functionIndex := f, instructionIndex := pc, leftEdge := pc - 1,
                  rightEdge := match e with
                    | some e => e - 1
                    | none => i } :: sites)
      | [] => none
  | pc, stack, _ :: ops => censusOps f (pc + 1) stack ops

/-- The complete join-site census of the file, function by function. -/
def census (prog : IRProg) : Option (List JoinSite) := do
  let per ← ((List.range prog.funs.length).zip prog.funs).mapM (fun (f, fn) =>
    censusOps f 0 [] fn.ops)
  pure per.flatten

/-! ### Whole-file validation -/

/-- The declared type of a place: `deref` follows a reference to its target,
    `field j` selects field `j` of a struct. Raw `deref` instructions are
    legal whenever the declared type is a reference. -/
def placeType (types : List TypeDef) : Nat → List Proj → Option Nat
  | ty, [] => some ty
  | ty, .deref :: ps =>
      match types[ty]? with
      | some (.ref _ t) => placeType types t ps
      | _ => none
  | ty, .field j :: ps =>
      match types[ty]? with
      | some (.struct fs) =>
          match fs[j]? with
          | some t => placeType types t ps
          | none => none
      | _ => none

def placeOK (types : List TypeDef) (locals : List Nat) (pl : RawPlace) : Bool :=
  match locals[pl.root]? with
  | some ty => (placeType types ty pl.projs).isSome
  | none => false

def opOK (types : List TypeDef) (locals : List Nat) (op : IROp) : Bool :=
  let inRange := fun (i : Nat) => decide (i < locals.length)
  match op with
  | .value d => inRange d
  | .unary d s => inRange d && inRange s
  | .binary d a b => inRange d && inRange a && inRange b
  | .read d pl => inRange d && placeOK types locals pl
  | .assign s pl => inRange s && placeOK types locals pl
  | .borrow d pl => inRange d && placeOK types locals pl
  | .drop pl => placeOK types locals pl
  | .struct d fs => inRange d && fs.all inRange
  | .ifOp c => inRange c
  | .elseOp => true
  | .endOp => true
  | .ret s => inRange s

def typeDefOK (n : Nat) : TypeDef → Bool
  | .scalar => true
  | .ref _ t => decide (t < n)
  | .struct fs => fs.all (fun t => decide (t < n))

/-- Every function, with or without joins: parameters within the locals,
    result and local types in the table, every instruction's locals and
    places valid, and a derivable context (no unsupported or cyclic local). -/
def funOK (prog : IRProg) (f : Nat) (fn : IRFun) : Bool :=
  decide (fn.params ≤ fn.locals.length) && decide (fn.result < prog.types.length) &&
  fn.locals.all (fun t => decide (t < prog.types.length)) &&
  fn.ops.all (opOK prog.types fn.locals) &&
  (contextOf prog f).isSome

def progOK (prog : IRProg) : Bool :=
  prog.types.all (typeDefOK prog.types.length) &&
  ((List.range prog.funs.length).zip prog.funs).all (fun (f, fn) => funOK prog f fn)

/-- Decode and validate the complete quoted canonical file. -/
def decodeIR (rows : List String) : Option IRProg :=
  match readIR rows with
  | some prog => if progOK prog = true then some prog else none
  | none => none

theorem decodeIR_valid {rows : List String} {prog : IRProg}
    (h : decodeIR rows = some prog) : progOK prog = true := by
  unfold decodeIR at h
  split at h
  next p _ =>
    split at h
    next ok => cases h; exact ok
    next => cases h
  next => cases h

theorem decodeCapture_nonempty {rows : List String} {packets : List Packet}
    (h : decodeCapture rows = some packets) : packets ≠ [] := by
  intro e
  subst e
  unfold decodeCapture at h
  cases t : rowTokens rows with
  | none => simp [t] at h
  | some ts =>
      cases q : pPackets ts.length ts with
      | none => simp [t, q] at h
      | some xs =>
          cases xs with
          | nil => simp [t, q] at h
          | cons x xs => simp [t, q] at h

/-! ## Binding -/

inductive Outcome where
  | accepted
  | irRefused
  | malformedPacket
  | censusMismatch
  | contextMismatch (packet : Nat)
  | rejected (packet : Nat)
  | notConsumed (packet : Nat)
  deriving DecidableEq, Repr

/-- A join whose predecessor edge is another join's `end` consumes exactly
    that join's validated candidate. -/
def consumedB (all : List Packet) (q : Packet) : Bool :=
  all.all (fun p =>
    !(eqb p.input.site.functionIndex q.input.site.functionIndex &&
      eqb p.input.site.instructionIndex q.input.site.leftEdge) ||
    eqb q.input.left p.cert.candidate) &&
  all.all (fun p =>
    !(eqb p.input.site.functionIndex q.input.site.functionIndex &&
      eqb p.input.site.instructionIndex q.input.site.rightEdge) ||
    eqb q.input.right p.cert.candidate)

def checkPackets (prog : IRProg) (all : List Packet) : Nat → List Packet → Outcome
  | _, [] => .accepted
  | k, pk :: pks =>
      if contextOf prog pk.input.site.functionIndex = some pk.context then
        if validateJoin pk.context pk.input pk.cert = true then
          if consumedB all pk = true then checkPackets prog all (k + 1) pks
          else .notConsumed k
        else .rejected k
      else .contextMismatch k

def bindCapture (ir capture : List String) : Outcome :=
  match decodeIR ir with
  | none => .irRefused
  | some prog =>
      match census prog with
      | none => .irRefused
      | some sites =>
          match decodeCapture capture with
          | none => .malformedPacket
          | some pks =>
              if pks.map (fun pk => pk.input.site) = sites then checkPackets prog pks 0 pks
              else .censusMismatch

theorem checkPackets_accepted {prog : IRProg} {all : List Packet} :
    ∀ {k : Nat} {pks : List Packet}, checkPackets prog all k pks = .accepted →
      ∀ pk ∈ pks, contextOf prog pk.input.site.functionIndex = some pk.context ∧
        validateJoin pk.context pk.input pk.cert = true ∧ consumedB all pk = true
  | _, [], _, pk, hpk => absurd hpk List.not_mem_nil
  | k, q :: qs, h, pk, hpk => by
      unfold checkPackets at h
      split at h
      next ctx =>
        split at h
        next valid =>
          split at h
          next used =>
            rcases List.mem_cons.1 hpk with e | hpk
            · subst e; exact ⟨ctx, valid, used⟩
            · exact checkPackets_accepted h pk hpk
          next => cases h
        next => cases h
      next => cases h

theorem consumedB_sound {all : List Packet} {q : Packet} (h : consumedB all q = true) :
    ∀ p ∈ all, p.input.site.functionIndex = q.input.site.functionIndex →
      (p.input.site.instructionIndex = q.input.site.leftEdge →
        q.input.left = p.cert.candidate) ∧
      (p.input.site.instructionIndex = q.input.site.rightEdge →
        q.input.right = p.cert.candidate) := by
  simp only [consumedB, Bool.and_eq_true, List.all_eq_true] at h
  intro p hp fe
  constructor
  · intro ie
    have := h.1 p hp
    rw [eqb_iff.2 fe, eqb_iff.2 ie] at this
    exact eqb_iff.1 (by simpa using this)
  · intro ie
    have := h.2 p hp
    rw [eqb_iff.2 fe, eqb_iff.2 ie] at this
    exact eqb_iff.1 (by simpa using this)


/-- File binding: complete IR decoding and whole-file validation, a nonempty
    capture, the complete join census, IR-derived contexts, validation of
    every selected join and exact candidate consumption across adjacent joins
    yield representation preservation at every bound site. This states no
    claim that production execution produced the decoded snapshots. -/
theorem bind_joins_sound {ir capture : List String} (bound : bindCapture ir capture = .accepted) :
    ∃ prog packets, decodeIR ir = some prog ∧ progOK prog = true ∧
      decodeCapture capture = some packets ∧ packets ≠ [] ∧
      census prog = some (packets.map (fun pk => pk.input.site)) ∧
      ∀ pk ∈ packets,
        contextOf prog pk.input.site.functionIndex = some pk.context ∧
        validateJoin pk.context pk.input pk.cert = true ∧
        pk.input.site = pk.cert.site ∧
        (∀ p ∈ packets, p.input.site.functionIndex = pk.input.site.functionIndex →
          (p.input.site.instructionIndex = pk.input.site.leftEdge →
            pk.input.left = p.cert.candidate) ∧
          (p.input.site.instructionIndex = pk.input.site.rightEdge →
            pk.input.right = p.cert.candidate)) ∧
        ∀ (w : World) (s : Sigma),
          (Represents pk.context w pk.input.left s ∨ Represents pk.context w pk.input.right s) →
          Represents pk.context w pk.cert.candidate s := by
  unfold bindCapture at bound
  split at bound
  · cases bound
  next prog hprog =>
    split at bound
    · cases bound
    next sites hsites =>
      split at bound
      · cases bound
      next pks hpks =>
        split at bound
        next same =>
          refine ⟨prog, pks, hprog, decodeIR_valid hprog, hpks, decodeCapture_nonempty hpks,
            same ▸ hsites, fun pk hpk => ?_⟩
          obtain ⟨ctx, valid, used⟩ := checkPackets_accepted bound pk hpk
          exact ⟨ctx, valid, (validateJoin_parts valid).1, consumedB_sound used,
            fun w s rep => join_certificate_sound pk.context w pk.input pk.cert valid s rep⟩
        next => cases bound

end Vva.AncestryJoin
