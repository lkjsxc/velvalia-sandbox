import Init

/-!
Finite unit effects at the descriptor boundary. A candidate supplies rows separately.
Sites, cleanup shapes, imported contracts and constructions determine the abstract
events even when no candidate is available. Nothing here certifies extraction from
velvalia IR, authentication, capability provenance, termination or native behavior.

The three lists are the literal parse/as_str, pure and synthetic cleanup inventory
in src/ir.vva at 91376fd4. In particular child termination and wait are intrinsics.
-/
namespace Vva.UnitEffects

def hostNames : List String :=
  ["channel_receive", "channel_receive_file", "channel_send", "channel_send_file",
   "child_request_stop", "child_terminate", "child_wait", "clock_read",
   "clock_unix_nanoseconds", "clock_unix_seconds", "connector_connect",
   "connector_connect_deadline", "directory_create", "directory_create_new",
   "directory_create_private", "directory_identity", "directory_open", "directory_open_append",
   "directory_open_directory", "directory_open_regular", "directory_read", "directory_remove",
   "directory_rename", "directory_rename_new", "directory_rewind", "directory_sync",
   "directory_unix_connect", "entropy_fill", "environment_copy", "environment_len",
   "file_duplicate", "file_executable", "file_lock_exclusive", "file_lock_wait",
   "file_map_readonly", "file_modified_nanoseconds", "file_read", "file_readonly",
   "file_receive_message", "file_rewind", "file_seal", "file_seek", "file_send_message",
   "file_set_nonblocking", "file_set_private", "file_sync", "file_truncate", "file_write",
   "foreign_exchange", "foreign_finish", "foreign_image", "foreign_run", "foreign_start",
   "image_buffer", "image_spawn", "listener_accept", "listener_accept_nodelay",
   "listener_address", "listener_set_nonblocking", "process_spawn", "read_directory_open",
   "read_directory_open_directory", "read_region_bytes", "read_region_len",
   "readiness_unwatch_file", "readiness_unwatch_listener", "readiness_unwatch_stop",
   "readiness_wait", "readiness_watch_file", "readiness_watch_listener", "readiness_watch_stop",
   "stderr_write", "stdin_read", "stdout_write", "stop_requested", "stop_target",
   "tcp_port_connector", "worker_receive", "worker_receive_file", "worker_result",
   "worker_send", "worker_send_file", "worker_terminate", "worker_wait", "world_arg_copy",
   "world_arg_count", "world_arg_len", "world_clock", "world_connector", "world_directory",
   "world_entropy", "world_exit_status", "world_file", "world_listen", "world_open_executable",
   "world_pipe", "world_process", "world_readiness", "world_stderr", "world_stdin",
   "world_stdout", "world_stop", "world_tcp_port", "world_unix_connect", "world_unix_listen"]

def nonhostNames : List String :=
  ["arena_incarnation", "array_repeat", "assert", "box_new", "cast", "cell_get",
   "cell_into_inner", "cell_new", "cell_replace", "char_from_u32", "clone", "disjoint_mut",
   "f32_from_bits", "f32_to_bits", "f64_from_bits", "f64_to_bits", "refcell_try_borrow",
   "refcell_try_borrow_mut", "replace", "str_as_bytes", "str_from_utf8", "str_len", "vec_len",
   "vec_new", "vec_pop", "vec_push"]

def cleanupNames : List String :=
  ["channel_close", "directory_close", "file_close", "foreign_command_close",
   "foreign_session_kill_reap_close", "image_close", "listener_close", "null_device_close",
   "read_region_unmap_close", "readiness_close", "stop_close", "worker_kill_reap_close"]

/-- Membership evidence closes the universe without accepting unknown strings by
complement. Host intrinsics and synthetic cleanup have distinct constructors. -/
inductive Operation where
  | hostOp (name : String) (known : name ∈ hostNames)
  | computation (name : String) (known : name ∈ nonhostNames)
  | close (name : String) (known : name ∈ cleanupNames)
  deriving DecidableEq

def Operation.name : Operation → String
  | .hostOp n _ | .computation n _ | .close n _ => n

def Operation.host : Operation → Bool
  | .computation .. => false
  | _ => true

def Operation.intrinsic : Operation → Bool
  | .close .. => false
  | _ => true

def decode (name : String) : Option Operation :=
  if h : name ∈ hostNames then some (.hostOp name h)
  else if h : name ∈ nonhostNames then some (.computation name h)
  else if h : name ∈ cleanupNames then some (.close name h)
  else none

abbrev Row := List Operation
abbrev Canonical (r : Row) := r.Pairwise (fun x y => x.name < y.name)
abbrev HostRow (r : Row) := Canonical r ∧ ∀ op ∈ r, op.host = true
abbrev Included (a b : Row) := ∀ op ∈ a, op ∈ b

def host (r : Row) : Row := r.filter Operation.host
def nonhost (r : Row) : Row := r.filter (fun op => !op.host)

def bottom : Row := []
-- Structural recursion keeps the union reducible by the kernel on literal graphs.
def insertOp (op : Operation) : Row → Row
  | [] => [op]
  | x :: xs =>
    if op = x then x :: xs
    else if op.name < x.name then op :: x :: xs
    else x :: insertOp op xs

/-- Union of two canonical rows in wire spelling order. -/
def join : Row → Row → Row
  | [], b => b
  | x :: xs, b => insertOp x (join xs b)

def top : Row :=
  join (hostNames.attach.map fun n => Operation.hostOp n.val n.property)
    (join (nonhostNames.attach.map fun n => Operation.computation n.val n.property)
      (cleanupNames.attach.map fun n => Operation.close n.val n.property))

def effective (declared : Option Row) (raw : Row) : Row :=
  match declared with
  | none => raw
  | some ceiling => join ceiling (nonhost raw)

/-- Check supplied host tags and wire order before admitting a row. -/
def decodeRow (wire : List (String × Bool)) : Option Row := do
  let row ← wire.mapM fun (name, tag) => do
    let op ← decode name
    if op.host = tag then some op else none
  if Canonical row then some row else none

structure UnitKey where
  principal : String
  identity : String
  deriving DecidableEq

abbrev UnitKey.WellFormed (k : UnitKey) := k.principal ≠ "" ∧ k.identity ≠ ""

inductive Kind where
  | function | cleanup
  deriving DecidableEq

/-- A symbol is a unit-local key. Type and function keys have separate namespaces. -/
structure Id where
  scope : UnitKey
  symbol : String
  kind : Kind
  deriving DecidableEq

abbrev Id.WellFormed (i : Id) := i.scope.WellFormed ∧ i.symbol ≠ ""

structure Binding where
  owner : UnitKey
  name : String
  deriving DecidableEq

def Binding.function (b : Binding) : Id := ⟨b.owner, b.name, .function⟩

abbrev Binding.WellFormed (b : Binding) := b.owner.WellFormed ∧ b.name ≠ ""

structure Contract where
  binding : Binding
  signature : String
  declared : Option Row
  row : Row
  deriving DecidableEq

abbrev Contract.WellFormed (c : Contract) :=
  c.binding.WellFormed ∧ c.signature ≠ "" ∧ Canonical c.row ∧
    ∀ bound ∈ c.declared, HostRow bound ∧ host c.row = bound

inductive Dispatch where
  | callable
  | method (slot : String)
  | dynDrop
  deriving DecidableEq

structure Promise where
  token : String
  mode : Dispatch
  allowed : Row
  deriving DecidableEq

abbrev Promise.WellFormed (p : Promise) := p.token ≠ "" ∧ HostRow p.allowed

def Promise.targetKind (p : Promise) : Kind :=
  match p.mode with
  | .dynDrop => .cleanup
  | _ => .function

inductive Action where
  | intrinsic (op : Operation)
  | call (target : Id)
  | drop (ty : Id)
  | dropIf (ty : Id)
  | invoke (promise : Promise)
  | dynCall (slot : String) (promise : Promise)

structure Site where
  ordinal : Nat
  action : Action

def Action.Legal : Action → Prop
  | .intrinsic op => op.intrinsic = true
  | .invoke p => p.WellFormed ∧ p.mode = .callable
  | .dynCall slot p => slot ≠ "" ∧ p.WellFormed ∧ p.mode = .method slot
  | _ => True

instance (a : Action) : Decidable a.Legal := by
  cases a <;> unfold Action.Legal <;> infer_instance

inductive Resource where
  | file | readFile | directory | readDirectory | image | channel | worker
  | readRegion | foreignCommand | foreignSession | nullDevice | listener
  | readiness | stop | child

def Resource.labels : Resource → Row
  | .file | .readFile => [.close "file_close" (by decide)]
  | .directory | .readDirectory => [.close "directory_close" (by decide)]
  | .image => [.close "image_close" (by decide)]
  | .channel => [.close "channel_close" (by decide)]
  | .worker => [.close "worker_kill_reap_close" (by decide)]
  | .readRegion => [.close "read_region_unmap_close" (by decide)]
  | .foreignCommand => [.close "foreign_command_close" (by decide)]
  | .foreignSession => [.close "foreign_session_kill_reap_close" (by decide)]
  | .nullDevice => [.close "null_device_close" (by decide)]
  | .listener => [.close "listener_close" (by decide)]
  | .readiness => [.close "readiness_close" (by decide)]
  | .stop => [.close "stop_close" (by decide)]
  | .child => [.hostOp "child_terminate" (by decide), .hostOp "child_wait" (by decide)]

/-- Field and variant positions retain provenance. Opaque observations are explicit
inputs from the pre-erasure graph. An absent binding is unsupported. -/
inductive Shape where
  | scalar
  | ref (referent : Id)
  | slice (referent : Id)
  | guard (referent : Id)
  | struct (fields : List Id)
  | enumeration (variants : List (List Id))
  | array (length : Nat) (element : Id)
  | vec (element : Id)
  | box (element : Id)
  | cell (element : Id)
  | refCell (element : Id)
  | resource (r : Resource)
  | dyn (promise : Promise)
  | observed (origin : Option Binding) (labels : Row) (destructors : List Id)

def Shape.Legal : Shape → Prop
  | .dyn p => p.WellFormed ∧ p.mode = .dynDrop
  | .observed origin labels _ =>
    origin.isSome = true ∧ (∀ b ∈ origin, b.WellFormed) ∧ HostRow labels
  | _ => True

instance (s : Shape) : Decidable s.Legal := by
  cases s <;> unfold Shape.Legal <;> infer_instance

def Shape.children : Shape → List Id
  | .struct fields => fields
  | .enumeration variants => variants.flatten
  | .array 0 _ => []
  | .array _ x | .vec x | .box x | .cell x | .refCell x => [x]
  | _ => []

/-- These references must resolve, but carry no owning traversal. -/
def Shape.borrowed : Shape → List Id
  | .ref x | .slice x | .guard x | .array 0 x => [x]
  | _ => []

inductive Body where
  | defined (signature : String) (declared : Option Row) (sites : List Site)
  | imported (expected : Contract)
  | cleanup (destructors : List Id) (shape : Shape)

structure Node where
  key : Id
  body : Body

def Node.declared (n : Node) : Option Row :=
  match n.body with
  | .defined _ d _ => d
  | .imported c => c.declared
  | .cleanup .. => none

def Node.expected (n : Node) : Option Contract :=
  match n.body with
  | .imported c => some c
  | _ => none

/-- All full-row edges are derived here, including dormant and conditional sites. -/
abbrev Edge := Kind × Id

def Node.edges (n : Node) : List Edge :=
  match n.body with
  | .defined _ _ sites => sites.filterMap fun s =>
    match s.action with
    | .call t => some (.function, t)
    | .drop t | .dropIf t => some (.cleanup, t)
    | _ => none
  | .imported _ => []
  | .cleanup ds shape =>
    let calls := match shape with
      | .observed _ _ observed => ds ++ observed
      | _ => ds
    calls.map (fun t => (.function, t)) ++ shape.children.map (fun t => (.cleanup, t))

def Node.references (n : Node) : List Edge :=
  n.edges ++ match n.body with
    | .cleanup _ s => s.borrowed.map (fun t => (.cleanup, t))
    | _ => []

def Node.immediate (n : Node) : Row :=
  match n.body with
  | .defined _ _ sites => sites.filterMap fun s =>
    match s.action with
    | .intrinsic op => some op
    | _ => none
  | .cleanup _ (.resource r) => r.labels
  | _ => []

def Node.observations (n : Node) : Row :=
  match n.body with
  | .cleanup _ (.observed _ labels _) => labels
  | _ => []

def Node.promises (n : Node) : List Promise :=
  match n.body with
  | .defined _ _ sites => sites.filterMap fun s =>
    match s.action with
    | .invoke p | .dynCall _ p => some p
    | _ => none
  | .cleanup _ (.dyn p) => [p]
  | _ => []

def Node.charges (n : Node) : Row :=
  n.immediate ++ n.observations ++ n.promises.flatMap Promise.allowed

/-- Information visible at every reference. A defining function's binding comes
from its own scoped key, never from a consumer or a re-exporting unit. -/
structure Summary where
  kind : Kind
  declared : Option Row
  effects : Row
  contract : Option Contract
  deriving DecidableEq

def Node.summary (n : Node) (r : Row) : Summary :=
  let effects := effective n.declared r
  let contract := match n.body with
    | .defined sig d _ => some ⟨⟨n.key.scope, n.key.symbol⟩, sig, d, effects⟩
    | .imported c => some c
    | .cleanup .. => none
  ⟨n.key.kind, n.declared, effects, contract⟩

def Contract.summary (c : Contract) : Summary := ⟨.function, c.declared, c.row, some c⟩

def Node.Legal (n : Node) (r : Row) : Prop :=
  n.key.WellFormed ∧ Canonical r ∧ Canonical (effective n.declared r) ∧
  (∀ c ∈ n.declared, HostRow c) ∧
  match n.body with
  | .defined sig _ sites =>
    n.key.kind = .function ∧ sig ≠ "" ∧ (sites.map Site.ordinal).Nodup ∧
      ∀ s ∈ sites, s.action.Legal
  | .imported c => n.key.kind = .function ∧ c.WellFormed ∧ r = c.row ∧
      effective c.declared r = c.row
  | .cleanup _ shape => n.key.kind = .cleanup ∧ shape.Legal

instance (n : Node) (r : Row) : Decidable (n.Legal r) := by
  unfold Node.Legal
  cases n.body <;> infer_instance

/-- A dyn construction declares the entire slot inventory separately from the
selected implementations. The payload exists exactly for an owning witness. -/
inductive Construction where
  | bind (promise : Promise) (target : Id)
  | dyn (token : String) (slots : List (String × Row)) (methods : List (String × Id))
      (owned : Bool) (dropRow : Row) (payload : Option Id)

structure Witness where
  origin : UnitKey × Nat
  construction : Construction

def Construction.Legal : Construction → Prop
  | .bind p _ => p.WellFormed ∧ p.mode = .callable
  | .dyn token slots methods owned dropRow payload =>
    token ≠ "" ∧ HostRow dropRow ∧ owned = payload.isSome ∧
    (slots.map Prod.fst).Nodup ∧ (methods.map Prod.fst).Nodup ∧
    (∀ s ∈ slots, s.1 ≠ "" ∧ HostRow s.2 ∧ s.1 ∈ methods.map Prod.fst) ∧
    (∀ m ∈ methods, m.1 ∈ slots.map Prod.fst)

instance (w : Construction) : Decidable w.Legal := by
  cases w <;> unfold Construction.Legal <;> infer_instance

/-- Exact slot identity drives selection even if methods arrive in another order.
A Bind is construction only. It adds no charges to the enclosing function. -/
def Witness.entries (w : Witness) : List (Promise × Id) :=
  match w.construction with
  | .bind p target => [(p, target)]
  | .dyn token slots methods _ dropRow payload =>
    let selected := slots.flatMap fun s =>
      methods.filterMap fun m =>
        if s.1 = m.1 then some (Promise.mk token (.method s.1) s.2, m.2) else none
    selected ++ payload.toList.map (fun t => (⟨token, .dynDrop, dropRow⟩, t))

structure Publication where
  slot : Binding
  root : Id
  claim : Contract

/-- The alias map is the sole indirection for *all* references, including
publication roots. Linking changes destinations, never the descriptors.
A surviving key always resolves to itself. -/
structure Graph where
  nodes : List Node
  aliases : List (Id × Id)
  witnesses : List Witness
  publications : List Publication

def initial (nodes : List Node) (ws : List Witness := []) (ps : List Publication := []) : Graph :=
  ⟨nodes, nodes.map (fun n => (n.key, n.key)), ws, ps⟩

abbrev Assignment := List (Id × Row)

def Graph.resolve (g : Graph) (ref : Id) : Option Id :=
  (g.aliases.find? (fun a => decide (a.1 = ref))).map Prod.snd

def Graph.node (g : Graph) (id : Id) : Option Node :=
  g.nodes.find? fun n => decide (n.key = id)

def rowAt (a : Assignment) (id : Id) : Option Row :=
  (a.find? fun e => decide (e.1 = id)).map Prod.snd

def summaryAt (g : Graph) (a : Assignment) (ref : Id) : Option Summary := do
  let key ← g.resolve ref
  let n ← g.node key
  return n.summary (← rowAt a key)

/-! Declarative obligations. Quantify over the finite tables and their members,
independently of the lookup implementation and the executable validator. -/

def Resolves (g : Graph) (ref : Id) (n : Node) : Prop :=
  n ∈ g.nodes ∧ (ref, n.key) ∈ g.aliases

def Provides (g : Graph) (a : Assignment) (ref : Id) (s : Summary) : Prop :=
  ∃ n r, Resolves g ref n ∧ (n.key, r) ∈ a ∧ n.summary r = s

def Requires (g : Graph) (a : Assignment) (ref : Id) (p : Summary → Prop) : Prop :=
  ∃ s, Provides g a ref s ∧ p s

abbrev UniqueKeys (g : Graph) (a : Assignment) :=
  (g.nodes.map Node.key).Nodup ∧ (a.map Prod.fst).Nodup ∧
  (g.aliases.map Prod.fst).Nodup ∧ (g.witnesses.map Witness.origin).Nodup ∧
  (g.publications.map Publication.slot).Nodup

abbrev ImportExact (n : Node) (r : Row) :=
  ∀ c ∈ n.expected, r = c.row ∧ n.summary r = c.summary

def ReferenceValid (g : Graph) (a : Assignment) (n : Node) : Prop :=
  ∀ e ∈ n.references, Requires g a e.2 (fun s => s.kind = e.1)

def WitnessValid (g : Graph) (a : Assignment) (w : Witness) : Prop :=
  w.origin.1.WellFormed ∧ w.construction.Legal ∧
    ∀ b ∈ w.entries, Requires g a b.2 (fun s => s.kind = b.1.targetKind)

def Published (g : Graph) (a : Assignment) (p : Publication) : Prop :=
  p.slot.WellFormed ∧ p.root.scope = p.slot.owner ∧ p.claim.WellFormed ∧
    Provides g a p.root p.claim.summary

structure ShapeValid (g : Graph) (a : Assignment) : Prop where
  unique : UniqueKeys g a
  nodes : ∀ n ∈ g.nodes, (n.key, n.key) ∈ g.aliases ∧ ReferenceValid g a n ∧
    ∃ r, (n.key, r) ∈ a ∧ n.Legal r
  rows : ∀ e ∈ a, ∃ n ∈ g.nodes, n.key = e.1
  aliases : ∀ x ∈ g.aliases, x.1.WellFormed ∧ Requires g a x.1 (fun s => s.kind = x.1.kind)
  witnesses : ∀ w ∈ g.witnesses, WitnessValid g a w
  publications : ∀ p ∈ g.publications, Published g a p

/-- Full edges propagate both projections. The host-only promise itself occurs
in charges. A dispatch target contributes no hidden non-host metadata there. -/
def Charged (project : Row → Row) (g : Graph) (a : Assignment) (n : Node) (r : Row) : Prop :=
  ImportExact n r ∧ Included (project n.charges) r ∧
  ∀ e ∈ n.edges, Requires g a e.2 (fun s => Included (project s.effects) r)

structure HostEffectClosed (g : Graph) (a : Assignment) : Prop where
  nodes : ∀ n ∈ g.nodes, ∃ r, (n.key, r) ∈ a ∧ Charged host g a n r ∧
    ∀ c ∈ n.declared, Included (host r) c
  witnesses : ∀ w ∈ g.witnesses, ∀ b ∈ w.entries,
    Requires g a b.2 (fun s => Included (host s.effects) b.1.allowed)

def ExposedMetadataConsistent (g : Graph) (a : Assignment) : Prop :=
  ∀ n ∈ g.nodes, ∃ r, (n.key, r) ∈ a ∧ Charged nonhost g a n r

structure Valid (g : Graph) (a : Assignment) : Prop where
  shape : ShapeValid g a
  closed : HostEffectClosed g a
  metadata : ExposedMetadataConsistent g a

/-! The traces are finite abstract prefixes, with no order, reachability or
termination claim. They use no candidate assignment. Every emitted label must
be a host operation. Set boundary to false to exclude the three open rules.
External events assume a promise, imported contract or opaque observation.
Actual site coverage, witness selection and hidden representation observations
must be justified separately by the extractor. -/

inductive Trace (g : Graph) (boundary : Bool) : Node → List Operation → Prop where
  | nil {n} (present : n ∈ g.nodes) : Trace g boundary n []
  | emit {n op} (present : n ∈ g.nodes) (source : op ∈ n.immediate)
      (isHost : op.host = true) : Trace g boundary n [op]
  | append {n xs ys} (left : Trace g boundary n xs) (right : Trace g boundary n ys) :
      Trace g boundary n (xs ++ ys)
  | descend {n e child es} (present : n ∈ g.nodes) (edge : e ∈ n.edges)
      (target : Resolves g e.2 child) (walk : Trace g boundary child es) :
      Trace g boundary n es
  | dispatch {n p w id child es} (present : n ∈ g.nodes) (use : p ∈ n.promises)
      (registered : w ∈ g.witnesses) (selected : (p, id) ∈ w.entries)
      (target : Resolves g id child) (walk : Trace g boundary child es) :
      Trace g boundary n es
  | observed {n op} (openStep : boundary = true) (present : n ∈ g.nodes)
      (source : op ∈ n.observations) (isHost : op.host = true) :
      Trace g boundary n [op]
  | promised {n p op} (openStep : boundary = true) (present : n ∈ g.nodes)
      (use : p ∈ n.promises) (source : op ∈ p.allowed) (isHost : op.host = true) :
      Trace g boundary n [op]
  | imported {n c op} (openStep : boundary = true) (present : n ∈ g.nodes)
      (leaf : n.expected = some c) (source : op ∈ c.row) (isHost : op.host = true) :
      Trace g boundary n [op]

end Vva.UnitEffects
