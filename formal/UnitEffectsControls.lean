import UnitEffects
import UnitEffectsCheck
import UnitEffectLink

/-! Literal graph controls. The twins change rows, ceilings or selections while
keeping the relevant sites. Refusals of malformed shapes are separate. All
expectations below reduce in the kernel on the ordinary validator and linker. -/
namespace Vva.UnitEffects.Controls

private def out : Operation := .hostOp "stdout_write" (by decide +kernel)
private def len : Operation := .computation "vec_len" (by decide +kernel)
private def strLen : Operation := .computation "str_len" (by decide +kernel)
private def closeFile : Operation := .close "file_close" (by decide +kernel)
private def terminate : Operation := .hostOp "child_terminate" (by decide +kernel)
private def waitChild : Operation := .hostOp "child_wait" (by decide +kernel)

private def scope : UnitKey := ⟨"R", "i1"⟩
private def fn (name : String) : Id := ⟨scope, name, .function⟩
private def ty (name : String) : Id := ⟨scope, name, .cleanup⟩

private def body (key : Id) (actions : List Action) (declared : Option Row := none)
    (signature : String := "sig0") : Node :=
  ⟨key, .defined signature declared (actions.zipIdx.map fun e => ⟨e.2, e.1⟩)⟩

private def cleanup (name : String) (shape : Shape) (ds : List Id := []) : Node :=
  ⟨ty name, .cleanup ds shape⟩

private abbrev Example := Node × Row

private def assignment (es : List Example) : Assignment :=
  es.map fun e => (e.1.key, e.2)

private def check (es : List Example) (ws : List Witness := []) : Bool :=
  checkEffects (initial (es.map Prod.fst) ws) (assignment es)

private def leaf (ops : Row) (raw : Row) (declared : Option Row := none) : Bool :=
  check [(body (fn "f") (ops.map Action.intrinsic) declared, raw)]

theorem empty_graph :
    check [] = true ∧ checkEffects (initial []) [(fn "missing", [])] = false := by
  decide +kernel

theorem pure_leaf :
    leaf [len] [len] = true ∧ host [len] = [] ∧ leaf [len] [] = false := by
  decide +kernel

theorem host_leaf :
    leaf [out] [out] (some [out]) = true ∧ leaf [out] [] (some [out]) = false ∧
    leaf [out] [out] (some []) = false := by
  decide +kernel

private def direct (ops raw caller : Row) (declared : Option Row := none) : Bool :=
  check [(body (fn "f") (ops.map Action.intrinsic) declared, raw),
         (body (fn "root") [.call (fn "f")], caller)]

theorem declared_promise :
    direct [] [] [out] (some [out]) = true ∧ direct [] [] [] (some [out]) = false ∧
    direct [] [] [] none = true := by
  decide +kernel

theorem direct_metadata :
    direct [len] [len] [len] (some []) = true ∧ direct [len] [len] [] (some []) = false ∧
    direct [len] [out, strLen, len] [out, strLen, len] = true ∧
    direct [len] [out, strLen, len] [out, len] = false := by
  decide +kernel

private def custom (destruction caller : Row) : Bool :=
  check [(body (fn "root") [.drop (ty "T")], caller),
         (cleanup "T" .scalar [fn "destroy"], destruction),
         (body (fn "destroy") [.intrinsic out], [out])]

theorem custom_destructor :
    custom [out] [out] = true ∧ custom [] [out] = false ∧ custom [out] [] = false := by
  decide +kernel

-- Only the second variant has a field. Every wrapper participates in the path.
private def nested (middle caller : Row) : Bool :=
  check [(body (fn "root") [.drop (ty "S")], caller),
         (cleanup "S" (.struct [ty "leaf", ty "E"]), [closeFile]),
         (cleanup "leaf" .scalar, []),
         (cleanup "E" (.enumeration [[], [ty "A"]]), [closeFile]),
         (cleanup "A" (.array 2 (ty "V")), [closeFile]),
         (cleanup "V" (.vec (ty "B")), middle),
         (cleanup "B" (.box (ty "C")), [closeFile]),
         (cleanup "C" (.cell (ty "R")), [closeFile]),
         (cleanup "R" (.refCell (ty "F")), [closeFile]),
         (cleanup "F" (.resource .readFile), [closeFile])]

private def noTraversal (count : Nat) : Bool :=
  check [(body (fn "root") [.drop (ty "S")], []),
         (cleanup "S" (.struct [ty "A", ty "R", ty "Sli", ty "G"]), []),
         (cleanup "A" (.array count (ty "F")), []),
         (cleanup "R" (.ref (ty "F")), []),
         (cleanup "Sli" (.slice (ty "F")), []),
         (cleanup "G" (.guard (ty "F")), []),
         (cleanup "F" (.resource .file), [closeFile])]

theorem structural_cleanup :
    nested [closeFile] [closeFile] = true ∧ nested [] [closeFile] = false ∧
    nested [closeFile] [] = false ∧ noTraversal 0 = true ∧ noTraversal 1 = false ∧
    check [(cleanup "T" (.vec (ty "T")), [])] = true := by
  decide +kernel

private def resource (kind : Resource) (row : Row) : Bool :=
  check [(cleanup "resource" (.resource kind), row)]

theorem child_cleanup :
    resource .child [terminate, waitChild] = true ∧ resource .child [terminate] = false ∧
    resource .child [waitChild] = false := by
  decide +kernel

private def dropSite (conditional : Bool) (row : Row) : Bool :=
  let action := if conditional then Action.dropIf (ty "F") else Action.drop (ty "F")
  check [(⟨fn "root", .defined "sig0" none [⟨47, action⟩]⟩, row),
         (cleanup "F" (.resource .file), [closeFile])]

theorem drop_if_dormant :
    dropSite true [closeFile] = true ∧ dropSite true [] = false ∧
    dropSite false [closeFile] = true ∧ dropSite false [] = false := by
  decide +kernel

-- Independent literal expectations for every recognized resource shape.
private def resources : List (Resource × Row) :=
  [(.file, [closeFile]), (.readFile, [closeFile]),
   (.directory, [.close "directory_close" (by decide)]),
   (.readDirectory, [.close "directory_close" (by decide)]),
   (.image, [.close "image_close" (by decide)]),
   (.channel, [.close "channel_close" (by decide)]),
   (.worker, [.close "worker_kill_reap_close" (by decide)]),
   (.readRegion, [.close "read_region_unmap_close" (by decide)]),
   (.foreignCommand, [.close "foreign_command_close" (by decide)]),
   (.foreignSession, [.close "foreign_session_kill_reap_close" (by decide)]),
   (.nullDevice, [.close "null_device_close" (by decide)]),
   (.listener, [.close "listener_close" (by decide)]),
   (.readiness, [.close "readiness_close" (by decide)]),
   (.stop, [.close "stop_close" (by decide)]),
   (.child, [terminate, waitChild])]

theorem close_vocabulary :
    (resources.all fun e => resource e.1 e.2 && !resource e.1 []) = true ∧
    resource .worker [closeFile] = false ∧ leaf [closeFile] [closeFile] = false ∧
    decodeRow [("file_close", true)] = some [closeFile] ∧
    decodeRow [("file_close", false)] = none ∧ decode "child_close" = none := by
  decide +kernel

private def callable (allowed : Row) : Promise := ⟨"Fn0", .callable, allowed⟩
private def slot (allowed : Row) : Promise := ⟨"Dyn0", .method "run", allowed⟩
private def dynDrop (allowed : Row) : Promise := ⟨"Dyn0", .dynDrop, allowed⟩
private def bindTarget (allowed : Row) (target : Id) : Witness :=
  ⟨(scope, 0), .bind (callable allowed) target⟩

private def dispatchOnly (action : Action) (r : Row) : Bool :=
  check [(body (fn "root") [action], r)]

private def bindOnly (allowed raw : Row) (declared : Option Row := none) : Bool :=
  check [(body (fn "root") [], []),
         (body (fn "target") (raw.map Action.intrinsic) declared, raw)]
        [bindTarget allowed (fn "target")]

theorem indirect_promise :
    dispatchOnly (.invoke (callable [out])) [out] = true ∧
    dispatchOnly (.invoke (callable [out])) [] = false ∧
    dispatchOnly (.dynCall "run" (slot [out])) [out] = true ∧
    dispatchOnly (.dynCall "run" (slot [out])) [] = false ∧
    bindOnly [out] [out] = true := by
  decide +kernel

theorem indirect_target :
    bindOnly [out] [out] = true ∧ bindOnly [] [out] = false ∧
    bindOnly [out] [] (some [out]) = true ∧ bindOnly [] [] (some [out]) = false := by
  decide +kernel

private def methods (allowed : Row) (targets : List (String × Id)) : Bool :=
  check [(body (fn "write") [.intrinsic out], [out]), (body (fn "quiet") [], [])]
    [⟨(scope, 1), .dyn "Dyn0" [("run", allowed), ("other", [])] targets false [] none⟩]

private def both : List (String × Id) := [("other", fn "quiet"), ("run", fn "write")]

theorem dyn_slot_target :
    methods [out] both = true ∧ methods [] both = false ∧
    methods [out] [("other", fn "write"), ("run", fn "quiet")] = false ∧
    methods [out] [("other", fn "quiet"), ("wrong", fn "write")] = false ∧
    methods [out] [("run", fn "write")] = false ∧
    methods [out] (both ++ [("run", fn "write")]) = false ∧
    dispatchOnly (.dynCall "wrong" (slot [out])) [out] = false ∧
    dispatchOnly (.invoke (slot [out])) [out] = false ∧
    dispatchOnly (.dynCall "run" (callable [out])) [out] = false := by
  decide +kernel

private def dropDyn (cleanupRow caller : Row) : Bool :=
  check [(body (fn "root") [.drop (ty "D")], caller),
         (cleanup "D" (.dyn (dynDrop [closeFile])), cleanupRow)]

theorem owning_dyn_cleanup :
    dropDyn [closeFile] [closeFile] = true ∧ dropDyn [] [closeFile] = false ∧
    dropDyn [closeFile] [] = false := by
  decide +kernel

private def dynWitness (owned : Bool) (promise : Row) (payload : Option Id) : Witness :=
  ⟨(scope, 1), .dyn "Dyn0" [("run", [])] [("run", fn "method")] owned promise payload⟩

-- Same payload and method inventory in the borrowed twin. Its method promise
-- cannot stand in for the independent owning drop promise.
private def payloadCheck (owned : Bool) (allowed : Row) (target : Option Id) : Bool :=
  check [(body (fn "method") [], []), (body (fn "destroy") [.intrinsic out], [out]),
         (cleanup "payload" (.resource .file) [fn "destroy"], [closeFile, out])]
    [dynWitness owned allowed target]

theorem owning_dyn_target :
    payloadCheck true [closeFile, out] (some (ty "payload")) = true ∧
    payloadCheck true [out] (some (ty "payload")) = false ∧
    payloadCheck true [closeFile] (some (ty "payload")) = false ∧
    payloadCheck false [] none = true ∧ payloadCheck true [closeFile, out] none = false ∧
    payloadCheck false [closeFile, out] (some (ty "payload")) = false := by
  decide +kernel

private def hidden : List Example :=
  [(body (fn "root") [.invoke (callable []), .dynCall "run" (slot []), .drop (ty "D")], []),
   (cleanup "D" (.dyn (dynDrop [])), []),
   (body (fn "method") [.intrinsic len], [len]),
   (cleanup "payload" .scalar [fn "method"], [len])]

theorem hidden_nonhost :
    check hidden [bindTarget [] (fn "method"), dynWitness true [] (some (ty "payload"))] = true ∧
    rowAt (assignment hidden) (fn "root") = some [] ∧
    rowAt (assignment hidden) (ty "payload") = some [len] := by
  decide +kernel

private def unitData (key : UnitKey) (rank : Nat) (deps : List UnitKey) (es : List Example)
    (pubs : List Publication := []) (ws : List Witness := []) : EffectUnit :=
  ⟨key, rank, deps, es.map Prod.fst, assignment es, ws, pubs⟩

private def cycle (first : Row) (ceiling : Option Row := none) : EffectUnit :=
  unitData scope 0 []
    [(body (fn "f") [.call (fn "g")] ceiling, first),
     (body (fn "g") [.call (fn "f"), .intrinsic out], [out])]

private def surplus : EffectUnit :=
  let k : UnitKey := ⟨"S", "i1"⟩
  let f : Id := ⟨k, "f", .function⟩
  let root : Id := ⟨k, "root", .function⟩
  unitData k 0 [] [(body f [.intrinsic len], [out, strLen, len]),
                   (body root [.call f], [out, strLen, len])]

-- Check the original identities and the independently expected raw and exported
-- rows, including surplus facts that no least solution would need.
private def unchanged (u : EffectUnit) (expected : Row) : Bool :=
  (linkUnits [u] []).any fun x =>
    decide (x.graph.aliases.length = 2) &&
    u.nodes.all fun n =>
      decide (x.graph.resolve n.key = some n.key ∧ rowAt x.rows n.key = some expected ∧
        (summaryAt x.graph x.rows n.key).map Summary.effects = some expected)

theorem recursive_closed :
    checkUnit (cycle [out]) = true ∧ unchanged (cycle [out]) [out] = true ∧
    checkUnit (cycle []) = false ∧ (linkUnits [cycle []] []).isSome = false ∧
    check [(body (fn "f") [.call (fn "f")], [])] = true ∧
    unchanged surplus [out, strLen, len] = true := by
  decide +kernel

-- The feedback row stays complete in both cases. Only the declaration changes.
theorem cyclic_ceiling :
    checkUnit (cycle [out] (some [out])) = true ∧
    checkUnit (cycle [out] (some [])) = false := by
  decide +kernel

theorem bad_vocabulary :
    hostNames.length = 105 ∧ nonhostNames.length = 26 ∧ cleanupNames.length = 12 ∧
    decodeRow [("stdout_write", true), ("vec_len", false)] = some [out, len] ∧
    decodeRow [("", true)] = none ∧ decodeRow [("unrecognized", false)] = none ∧
    decodeRow [("vec_len", true)] = none ∧ decodeRow [("stdout_write", false)] = none ∧
    decodeRow [("vec_len", false), ("vec_len", false)] = none ∧
    decodeRow [("vec_len", false), ("stdout_write", true)] = none ∧
    leaf [out, len] [out, len] = true ∧ leaf [out, len] [len, out] = false ∧
    leaf [len] [len, len] = false ∧ leaf [] [] (some [len]) = false := by
  decide +kernel

private def plain : Node := body (fn "target") []
private def duplicateSlots : Witness :=
  ⟨(scope, 1), .dyn "Dyn0" [("run", []), ("run", [])] [("run", fn "target")] false [] none⟩

theorem bad_reference :
    check [(plain, []), (body (fn "f") [.call plain.key], [])]
      [bindTarget [] plain.key] = true ∧
    dispatchOnly (.call plain.key) [] = false ∧
    check [(plain, []), (body (fn "f") [.drop plain.key], [])] = false ∧
    check [(cleanup "T" .scalar, [])] [bindTarget [] (ty "T")] = false ∧
    check [(plain, []), (plain, [])] = false ∧ checkEffects (initial [plain]) [] = false ∧
    checkEffects (initial [plain]) [(plain.key, []), (plain.key, [])] = false ∧
    check [(plain, [])] [duplicateSlots] = false ∧
    checkEffects { initial [plain] with aliases := [] } [(plain.key, [])] = false ∧
    checkEffects { initial [plain] with aliases := [(plain.key, plain.key), (plain.key, plain.key)] }
      [(plain.key, [])] = false ∧
    check [(cleanup "T" (.ref (ty "missing")), [])] = false ∧
    check [(plain, [])] [bindTarget [] plain.key, bindTarget [] plain.key] = false ∧
    check [(⟨fn "f", .defined "sig0" none [⟨3, .intrinsic len⟩, ⟨3, .intrinsic len⟩]⟩,
      [len])] = false := by
  decide +kernel

/-! Function-only vectors use P@i1/f, W@i1/i, C@i1/i and C@i1/root. In the
exact case P charges only vec_len today. Its declaration contributes stdout_write
at both clients, and the exposed non-host operation remains part of the contract. -/

private def producer : UnitKey := ⟨"P", "i1"⟩
private def wrapper : UnitKey := ⟨"W", "i1"⟩
private def client : UnitKey := ⟨"C", "i1"⟩
private def definition : Id := ⟨producer, "f", .function⟩
private def placeholder : Id := ⟨client, "i", .function⟩
private def root : Id := ⟨client, "root", .function⟩
private def intermediate : Id := ⟨wrapper, "i", .function⟩
private def contract : Contract := ⟨⟨producer, "f"⟩, "sig0", some [out], [out, len]⟩

private def provider (claim : Contract) (ops : Row) : EffectUnit :=
  unitData producer 0 []
    [(body definition (ops.map Action.intrinsic) claim.declared claim.signature, ops)]
    [⟨⟨producer, "f"⟩, definition, claim⟩]

private def current : EffectUnit := provider contract [len]

private def consumer (expected : Contract) (caller : Row) (via : UnitKey := producer)
    (rank : Nat := 1) : EffectUnit :=
  unitData client rank [via]
    [(⟨placeholder, .imported expected⟩, expected.row), (body root [.call placeholder], caller)]

private def exactClient : EffectUnit := consumer contract [out, len]
private def directChoice : Selection := ⟨placeholder, ⟨producer, "f"⟩⟩

private def matchesRows (result : Option Package) (raw : Row) : Bool :=
  result.any fun x =>
    decide (x.graph.resolve placeholder = some definition ∧
      x.graph.resolve definition = some definition ∧ x.graph.resolve root = some root ∧
      rowAt x.rows placeholder = none ∧ rowAt x.rows definition = some raw ∧
      rowAt x.rows root = some [out, len] ∧
      summaryAt x.graph x.rows placeholder = some contract.summary ∧
      (summaryAt x.graph x.rows root).map Summary.effects = some [out, len])

private def exactLink (p : EffectUnit) (raw : Row) : Bool :=
  let us := [p, exactClient]
  let joined := combine us
  us.all checkUnit && checkEffects joined.graph joined.rows &&
    matchesRows (replaceImport joined placeholder definition) raw &&
    ((linkUnits us [directChoice]).any fun x => decide (x.graph.aliases.length = 3)) &&
    matchesRows (linkUnits us [directChoice]) raw &&
    matchesRows (linkUnits us.reverse [directChoice]) raw

private def emptyImplementation : Bool :=
  let c := { contract with row := [out] }
  (linkUnits [provider c [], consumer c [out]] [directChoice]).any fun x =>
    decide (rowAt x.rows definition = some [] ∧ summaryAt x.graph x.rows placeholder = some c.summary)

theorem exact_substitution :
    exactLink current [len] = true ∧ exactLink (provider contract [out, len]) [out, len] = true ∧
    emptyImplementation = true ∧ checkUnit (consumer contract [len]) = false ∧
    (linkUnits [current, consumer contract [len]] [directChoice]).isSome = false ∧
    (linkUnits [consumer contract [len], current] [directChoice]).isSome = false ∧
    checkUnit { exactClient with rows := [(placeholder, [len]), (root, [out, len])] } = false := by
  decide +kernel

private def stale : Contract := { contract with row := [out] }

/-- The runner also asks Lean to prove the wrong expectation on this exact pair. -/
def staleNonhostAccepted : Bool :=
  (linkUnits [current, consumer stale [out]] [directChoice]).isSome

-- Each side must independently pass before these count as binding refusals.
private def stalePair (actual : EffectUnit) (expected : Contract) : Bool :=
  let us := [actual, consumer expected expected.row]
  us.all checkUnit && !(replaceImport (combine us) placeholder definition).isSome &&
    !(linkUnits us [directChoice]).isSome && !(linkUnits us.reverse [directChoice]).isSome

private def wider : Contract :=
  { contract with declared := some [closeFile, out], row := [closeFile, out, len] }

private def emptyBound : Contract := { contract with declared := some [], row := [] }

theorem stale_import :
    staleNonhostAccepted = false ∧ stalePair current stale = true ∧
    stalePair (provider wider [len]) contract = true ∧
    stalePair (provider emptyBound []) { emptyBound with declared := none } = true ∧
    stalePair current { contract with signature := "sig1" } = true ∧
    stalePair current { contract with binding := ⟨⟨"Q", "i1"⟩, "f"⟩ } = true ∧
    stalePair current { contract with binding := ⟨⟨"P", "i2"⟩, "f"⟩ } = true ∧
    stalePair current { contract with binding := ⟨producer, "g"⟩ } = true := by
  decide +kernel

private def reexport (record : Contract := contract) : EffectUnit :=
  unitData wrapper 1 [producer] [(⟨intermediate, .imported contract⟩, [out, len])]
    [⟨⟨wrapper, "f"⟩, intermediate, record⟩]

private def choices : List Selection :=
  [⟨intermediate, ⟨producer, "f"⟩⟩, ⟨placeholder, ⟨wrapper, "f"⟩⟩]

private def throughWrapper (expected : Contract := contract) : EffectUnit :=
  consumer expected expected.row wrapper 2

private def chainMatches (us : List EffectUnit) : Bool :=
  let result := linkUnits us choices
  matchesRows result [len] && result.any fun x =>
    decide (x.graph.aliases.length = 4 ∧ x.graph.resolve intermediate = some definition ∧
      rowAt x.rows intermediate = none ∧ summaryAt x.graph x.rows intermediate = some contract.summary)

private def wrongOrigin : Contract := { contract with binding := ⟨wrapper, "f"⟩ }

private def foreignType : Id := ⟨client, "Foreign", .cleanup⟩
private def localType : Id := ⟨client, "Local", .cleanup⟩
private def origin : Option Binding := some ⟨producer, "T"⟩

-- The imported destructor contributes its full contract. The observed label
-- is a separate host charge. Both kinds of destructor and both construction
-- modes reference the same import, so all four must survive its redirection.
private def observedClient (binding : Option Binding) (observedRow : Row)
    (labels : Row := [closeFile]) : EffectUnit :=
  unitData client 2 [wrapper]
    [(⟨placeholder, .imported contract⟩, [out, len]),
     (⟨foreignType, .cleanup [] (.observed binding labels [placeholder])⟩, observedRow),
     (⟨localType, .cleanup [placeholder] .scalar⟩, [out, len]),
     (body root [.drop foreignType, .dropIf localType, .invoke (callable [out]),
       .dynCall "run" (slot [out])], [closeFile, out, len])] []
    [⟨(client, 0), .bind (callable [out]) placeholder⟩,
     ⟨(client, 1), .dyn "Dyn0" [("run", [out])] [("run", placeholder)] false [] none⟩]

private def second : Id := ⟨client, "j", .function⟩

private def repeated (claim : Contract) : EffectUnit :=
  unitData client 1 [producer]
    [(⟨placeholder, .imported contract⟩, [out, len]), (⟨second, .imported claim⟩, claim.row),
     (body root [.call placeholder, .call second], [out, len])]

private def twice (claim : Contract) : Option Package :=
  linkUnits [current, repeated claim] [directChoice, ⟨second, ⟨producer, "f"⟩⟩]

private def redirects : Bool :=
  (linkUnits [current, reexport, observedClient origin [closeFile, out, len]] choices).any fun x =>
    checkEffects x.graph x.rows && decide (x.graph.resolve placeholder = some definition ∧
      x.graph.resolve intermediate = some definition ∧ rowAt x.rows root = some [closeFile, out, len])

theorem reexport_opaque :
    chainMatches [current, reexport, throughWrapper] = true ∧
    chainMatches [throughWrapper, reexport, current] = true ∧
    checkUnit (reexport wrongOrigin) = false ∧
    (linkUnits [current, reexport wrongOrigin, throughWrapper] choices).isSome = false ∧
    (linkUnits [throughWrapper, reexport wrongOrigin, current] choices).isSome = false ∧
    checkUnit (throughWrapper wrongOrigin) = true ∧
    (linkUnits [current, reexport, throughWrapper wrongOrigin] choices).isSome = false ∧
    (linkUnits [throughWrapper wrongOrigin, reexport, current] choices).isSome = false ∧
    redirects = true ∧ checkUnit (observedClient origin [out, len]) = false ∧
    checkUnit (observedClient origin [closeFile, out]) = false ∧
    checkUnit (observedClient none [closeFile, out, len]) = false ∧
    checkUnit (observedClient origin [closeFile, out, len] [closeFile, len]) = false ∧
    matchesRows (twice contract) [len] = true ∧
    ((twice contract).bind fun x => x.graph.resolve second) = some definition ∧
    checkUnit (repeated stale) = true ∧ (twice stale).isSome = false := by
  decide +kernel

private def anotherVersion : UnitKey := ⟨"P", "i2"⟩

-- Even an import whose key and publication agree with the original binding
-- cannot provide a definition. Test the pair in isolation from rank checks.
private def importOnly : EffectUnit :=
  unitData producer 0 [] [(⟨definition, .imported contract⟩, [out, len])] current.publications

private def refused (us : List EffectUnit) (selection : List Selection := [directChoice]) : Bool :=
  us.all checkUnit && !(linkUnits us selection).isSome

theorem dependency_selection :
    (linkUnits [current, exactClient] [directChoice]).isSome = true ∧
    refused [exactClient] = true ∧
    refused [current, unitData anotherVersion 0 [] [], exactClient] = true ∧
    refused [current, { exactClient with dependencies := [producer, anotherVersion] }] = true ∧
    refused [current, { exactClient with dependencies := [producer, client] }] = true ∧
    refused [{ current with dependencies := [client] }, exactClient] = true ∧
    refused [current, { exactClient with rank := 0 }] = true ∧
    checkUnit { exactClient with key := wrapper } = false ∧
    refused [current, exactClient] [] = true ∧
    refused [current, exactClient] [directChoice, directChoice] = true ∧
    refused [current, exactClient] [directChoice, ⟨root, ⟨producer, "f"⟩⟩] = true ∧
    refused [current, exactClient] [⟨placeholder, ⟨producer, "g"⟩⟩] = true ∧
    refused [current, exactClient] [⟨placeholder, ⟨anotherVersion, "f"⟩⟩] = true ∧
    refused [current, reexport, throughWrapper]
      [⟨intermediate, ⟨producer, "f"⟩⟩, directChoice] = true ∧
    refused [reexport, throughWrapper] choices = true ∧
    refused [{ current with publications := [] }, exactClient] = true ∧
    refused [importOnly, exactClient] = true ∧
    (replaceImport (combine [importOnly, exactClient]) placeholder definition).isSome = false := by
  decide +kernel

-- Construct a nonempty linked trace independently of its row proof. The direct
-- call follows a redirected placeholder. The Invoke finds a matching Bind
-- registered in the other unit. No open step is used in either traversal.
private def emitting : Node := body definition [.intrinsic out, .intrinsic len] (some [out])
private def caller : Node := body root [.call placeholder, .invoke (callable [out])] (some [out])
private def registered : Witness := ⟨(producer, 0), .bind (callable [out]) definition⟩
private def imported : Node := ⟨placeholder, .imported contract⟩
private def sending : EffectUnit :=
  unitData producer 0 [] [(emitting, [out, len])] current.publications [registered]
private def receiving : EffectUnit :=
  unitData client 1 [producer] [(imported, [out, len]), (caller, [out, len])]

example : ∃ x, linkUnits [sending, receiving] [directChoice] = some x ∧
    Trace x.graph false caller [out, out] ∧ Included [out, out] [out] := by
  have success : (linkUnits [sending, receiving] [directChoice]).isSome = true := by decide +kernel
  obtain ⟨x, linked⟩ := Option.isSome_iff_exists.mp success
  have facts := linked_effect_closure linked
  have recv : receiving ∈ [sending, receiving] := .tail _ (.head _)
  have start := facts.retained.locals caller (.tail _ (.tail _ (.head _))) rfl
  have dest := facts.retained.locals emitting (.head _) rfl
  have alias := (facts.imports receiving recv imported (.head _) contract rfl).1
  have witness : registered ∈ x.graph.witnesses := by
    rw [facts.retained.witnesses]
    exact .head _
  have leafStep : Trace x.graph false emitting [out] := .emit dest.1 (.head _) rfl
  have directStep : Trace x.graph false caller [out] :=
    .descend (e := (.function, placeholder)) start.1 (.head _) ⟨dest.1, alias⟩ leafStep
  have dynamicStep : Trace x.graph false caller [out] :=
    .dispatch (p := callable [out]) (id := definition) start.1 (.head _) witness (.head _)
      ⟨dest.1, (facts.valid.shape.nodes _ dest.1).1⟩ leafStep
  have walk := Trace.append directStep dynamicStep
  have bound := linked_trace_bounded (root := caller) (r := [out, len]) linked recv
    (.tail _ (.head _)) (.tail _ (.head _)) ⟨start.1, (facts.valid.shape.nodes _ start.1).1⟩ walk
  exact ⟨x, linked, walk, bound.2 [out] rfl⟩

end Vva.UnitEffects.Controls
