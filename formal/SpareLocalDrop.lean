import WholeLocalDrop

/-!
The provider takes and returns unit. Its complete body has no instruction
that writes the spare File local. Compare a conditional drop with omission,
then tighten only the caller ceiling. These are static graph traces. No
execution, initialization semantics or actual close is inferred from them.
-/
namespace Vva.UnitEffects.Scoped.Spare
open Coverage Pinned.Fixture

inductive Specimen where
  | guarded
  | omitted (empty : Bool)

def pin : Specimen → UnitKey
  | .guarded => spareIfPin
  | .omitted false => spareOffPin
  | .omitted true => spareOffEmptyPin

def text : Specimen → String
  | .guarded => spareIfText
  | .omitted false => spareOffText
  | .omitted true => spareOffEmptyText

def hasDrop : Specimen → Bool
  | .guarded => true
  | .omitted _ => false

def limit : Specimen → Row
  | .omitted true => []
  | _ => Resource.labels .file

private def release (s : Specimen) : Framing.Function :=
  ⟨"provider::release", 0, false, none, [("value", 0), ("spare", 7)],
    (if hasDrop s then ["@8 drop-if 1"] else []) ++ ["@10 return 0"]⟩

private def close (s : Specimen) : Framing.Function :=
  let row := match s with
    | .omitted true => "@0/17:2"
    | _ => "@0/17:2 file_close"
  ⟨"app::close", 0, false, some (row, limit s), [("value", 0), ("out", 0)],
    ["@18 call 1 0 0", "@19 return 1"]⟩

def layout (s : Specimen) : Framing.Layout :=
  { Framing.direct with functions := [release s, close s] }

set_option maxRecDepth 4096 in
theorem pair :
    [spareIfPin, spareOffPin, spareOffEmptyPin].map UnitKey.principal =
      List.replicate 3 directPin.principal ∧
    [spareIfPin.identity, spareOffPin.identity, spareOffEmptyPin.identity].Nodup ∧
    (linesOf spareIfText)[13]? = some "@8 drop-if 1" ∧
    linesOf spareOffText = (linesOf spareIfText).eraseIdx 13 ∧
    (linesOf spareOffText)[16]? = some "authority @0/17:2 file_close" ∧
    linesOf spareOffEmptyText = (linesOf spareOffText).set 16 "authority @0/17:2" := by
  exact ⟨rfl, by decide +kernel, rfl, rfl, rfl, rfl⟩

set_option maxRecDepth 4096 in
theorem measurements (s : Specimen) : Framing.Measured (pin s) (layout s) := by
  rcases s with _ | (_ | _) <;> exact ⟨by decide +kernel, rfl, rfl, rfl⟩

def signature := "(t0:())->t0:()"
def provider (p : UnitKey) : Decl := ⟨0, ⟨p, "provider::release", .function⟩, signature⟩
def app (p : UnitKey) : Decl := ⟨1, ⟨p, "app::close", .function⟩, signature⟩

def inventory (p : UnitKey) (guarded : Bool) (bound : Row) : Inventory :=
  let code : List Instruction :=
    (if guarded then [("@8", .drop true 1 [])] else []) ++ [("@10", .ret 0)]
  ⟨p, [⟨"provider::release", 0, none, [0, 7], code.zipIdx⟩,
    ⟨"app::close", 0, some bound, [0, 0],
      [(("@18", .call 1 0 0 "provider::release"), 0), (("@19", .ret 1), 1)]⟩]⟩

def decoded (p : UnitKey) (guarded : Bool) : TypedDrop.Decoded :=
  ⟨p, TypedDrop.Fixture.decoded.types, [("provider::release", [0, 7]), ("app::close", [0, 0])],
    if guarded then [⟨"provider::release", 0, 1, true⟩] else []⟩

-- Keep the same eight cleanup bodies and rows even without a drop site.
def graph (p : UnitKey) (guarded : Bool) (bound : Row) : Graph :=
  let sites : List Site := if guarded then [⟨0, .dropIf (Cleanup.key p 7)⟩] else []
  initial ([⟨(provider p).key, .defined signature none sites⟩,
    ⟨(app p).key, .defined signature (some bound) [⟨0, .call (provider p).key⟩]⟩] ++
    (Direct.Fixture.graphFor p (provider p).key).nodes.drop 2)

def rows (p : UnitKey) (owner caller : Row) : Assignment :=
  [((provider p).key, owner), ((app p).key, caller)] ++ (Direct.Fixture.rowsFor p).drop 2

theorem originals (s : Specimen) :
    let p := pin s
    let r := if hasDrop s then Resource.labels .file else []
    check p (text s) (inventory p (hasDrop s) (limit s)) [] [provider p, app p]
      (graph p (hasDrop s) (limit s)) (rows p r r) = true := by
  rcases s with _ | (_ | _) <;> decide +kernel

variable {s : Specimen} {c : Inventory} {cs : List FieldDrop.Claim} {ds : List Decl}
  {g : Graph} {a : Assignment}

-- The complete inventory fixes both signatures' local slots and all writes.
-- In particular the caller's destination 1 is in a different function.
set_option maxRecDepth 4096 in
theorem roots (h : check (pin s) (text s) c cs ds g a = true) :
    c = inventory (pin s) (hasDrop s) (limit s) ∧ cs = [] ∧
    extract (linesOf (text s)) c = some (.roots (decoded (pin s) (hasDrop s))) := by
  obtain ⟨_, scope, covered, _, _, d, read, ok⟩ := Pinned.accepted (accepted h).1
  have same : c = inventory (pin s) (hasDrop s) (limit s) := by
    have other := Pinned.accepted (accepted (originals s)).1
    have bodies := covered.bodies_eq other.2.2.1
    cases c
    exact congr (congrArg Inventory.mk scope) bodies
  have parsed : extract (linesOf (text s)) c =
      some (.roots (decoded (pin s) (hasDrop s))) := by
    rw [same]
    rcases s with _ | (_ | _) <;> rfl
  cases Option.some.inj (parsed.symm.trans read)
  exact ⟨same, List.isEmpty_iff.mp ok.1, parsed⟩

-- Every site must occur at a real instruction. A return after the first
-- instruction contributes no action, even one with an empty effect row.
private theorem first {p : UnitKey} {types names : List String} {i : Nat} {b : Block String}
    {d : Decl} {n : Node} {line loc : String} {op : Op}
    (bound : Bound p types names ds g i b d n)
    (head : b.code[0]? = some line) (parsed : parseLine names line = some (loc, op))
    (rest : b.code.tail = [] ∨ ∃ row src j, b.code.tail = [row] ∧
      parseLine names row = some (src, .ret j)) :
    ∃ sites, n.body = .defined d.signature b.declared sites ∧ Sites.At p types b g 0 op sites := by
  obtain ⟨sites, body, checked⟩ := bound.defined
  obtain ⟨forward, back⟩ := Sites.correspondence checked
  obtain ⟨_, _, read, atHead⟩ := forward 0 line head
  cases Option.some.inj (read.symm.trans parsed)
  have all : Sites.atOrdinal sites 0 = sites := by
    apply List.filter_eq_self.mpr
    intro s member
    obtain ⟨inside, row, pos⟩ := back s member
    cases idx : s.ordinal with
    | zero => simp [idx]
    | succ j =>
      obtain ⟨_, _, eq, atRow⟩ := forward s.ordinal row pos
      rw [idx, ← List.getElem?_tail] at pos
      rcases rest with done | ⟨last, src, k, tail, ret⟩
      · rw [done] at pos
        contradiction
      rw [tail] at pos
      cases j with
      | succ => contradiction
      | zero =>
        cases Option.some.inj pos
        cases Option.some.inj (eq.symm.trans ret)
        have silent : Sites.atOrdinal sites s.ordinal = [] := atRow
        rw [silent] at inside
        contradiction
  exact ⟨sites, body, all ▸ atHead⟩

/-- The caller has exactly one call. The t7 node exists even if the
provider has no actions. Both raw references may be aliases. -/
structure Route (s : Specimen) (g : Graph) (caller owner file : Node) (ref : Id) : Prop where
  callerIn : caller ∈ g.nodes
  callerKey : caller.key = (app (pin s)).key
  callerBody : caller.body = .defined signature (some (limit s)) [⟨0, .call ref⟩]
  target : Resolves g ref owner
  ownerKey : owner.key = (provider (pin s)).key
  fileIn : file ∈ g.nodes
  fileKey : file.key = Cleanup.key (pin s) 7
  fileBody : file.body = .cleanup [] (.resource .file)
  action : match s with
    | .guarded => ∃ dropRef, owner.body = .defined signature none [⟨0, .dropIf dropRef⟩] ∧
        Resolves g dropRef file
    | .omitted _ => owner.body = .defined signature none []

theorem route (s : Specimen) (h : check (pin s) (text s) c cs ds g a = true) :
    ∃ caller owner file ref, Route s g caller owner file ref := by
  have m := measurements s
  obtain ⟨d, owner, _, providerBound, _⟩ := actions m h (i := 0) (f := release s) rfl
  obtain ⟨e, caller, _, callerBound, _⟩ := actions m h (i := 1) (f := close s) rfl
  obtain ⟨file, fileBound⟩ := (cleanups m h).1 7 "type \"File\" file" rfl rfl
  obtain ⟨sites, body, ref, only, resolves⟩ :=
    first callerBound (line := "@18 call 1 0 0") (loc := "@18")
      (op := .call 1 0 0 "provider::release") rfl rfl
      (.inr ⟨"@19 return 1", "@19", 1, rfl, rfl⟩)
  have key : owner.key = (provider (pin s)).key := providerBound.target.trans providerBound.key
  have esig : signature = e.signature := by
    have read : Scoped.signature (layout s).types (close s).block = some signature := by
      rcases s with _ | (_ | _) <;> decide +kernel
    exact Option.some.inj (read.symm.trans callerBound.mapped)
  have dsig : signature = d.signature := by
    have read : Scoped.signature (layout s).types (release s).block = some signature := by
      rcases s with _ | (_ | _) <;> decide +kernel
    exact Option.some.inj (read.symm.trans providerBound.mapped)
  refine ⟨caller, owner, file, ref, callerBound.present, callerBound.target.trans callerBound.key,
    ?_, ⟨providerBound.present, by rw [key]; exact resolve_found resolves⟩, key, fileBound.present,
    fileBound.target, shape_at fileBound (ty := .leaf .file) rfl, ?_⟩
  · rw [esig, ← only]
    exact body
  cases s with
  | guarded =>
    obtain ⟨ss, defn, dropRef, k, atZero, index, dest⟩ :=
      first providerBound (line := "@8 drop-if 1") (loc := "@8") (op := .drop true 1 []) rfl rfl
        (.inr ⟨"@10 return 0", "@10", 0, rfl, rfl⟩)
    have seven : some 7 = some k := index
    cases Option.some.inj seven
    refine ⟨dropRef, ?_, fileBound.present, ?_⟩
    · rw [atZero, ← dsig] at defn
      exact defn
    · rw [fileBound.target]
      exact resolve_found dest
  | omitted empty =>
    obtain ⟨ss, defn, silent⟩ :=
      first providerBound (line := "@10 return 0") (loc := "@10") (op := .ret 0) rfl rfl (.inl rfl)
    have noSites : ss = [] := silent
    rw [noSites, ← dsig] at defn
    exact defn

/-- The guarded site forces a File charge in both assigned host rows,
including the caller's row before applying its declared ceiling. -/
theorem guarded (h : check spareIfPin spareIfText c cs ds g a = true) :
    ∃ caller owner file ref, Route .guarded g caller owner file ref ∧
      WholeLocal.Inherited g a caller owner ref := by
  obtain ⟨caller, owner, file, ref, r⟩ := route .guarded h
  obtain ⟨dropRef, body, hit⟩ := r.action
  have site : Direct.CallsAt caller 0 ref := ⟨_, _, _, r.callerBody, List.mem_cons_self⟩
  have cleanup : TypedDrop.DropsAt owner 0 true dropRef := ⟨_, _, _, body, List.mem_cons_self⟩
  refine ⟨caller, owner, file, ref, r,
    WholeLocal.inherited (measured (measurements .guarded) h).2.1 r.callerIn site r.target
      ?_ ?_ (.descend r.target.1 cleanup.edge hit (.emit hit.1 ?_ rfl))⟩
  · unfold Node.declared
    rw [body]
  · unfold Node.declared
    rw [r.callerBody]
    rfl
  · unfold Node.immediate
    rw [r.fileBody]
    exact List.mem_cons_self

-- Prove absence from the actions, independently of the chosen assignment.
-- A permissive ceiling does not imply an empty assigned row.
private theorem silent {caller owner n : Node} {ref : Id} {bound es : Row}
    (v : Valid g a) (target : Resolves g ref owner)
    (call : caller.body = .defined signature (some bound) [⟨0, .call ref⟩])
    (done : owner.body = .defined signature none [])
    (walk : Trace g false n es) (start : n = caller ∨ n = owner) : es = [] := by
  induction walk with
  | nil => rfl
  | append _ _ left right => rw [left start, right start]; rfl
  | emit _ source _ =>
    rcases start with rfl | rfl <;> simp [Node.immediate, call, done] at source
  | descend _ edge hit _ next =>
    rcases start with rfl | rfl
    · simp [Node.edges, call] at edge
      subst_vars
      exact next (.inr (v.shape.target_unique hit target))
    · simp [Node.edges, done] at edge
  | dispatch _ use _ _ _ _ _ =>
    rcases start with rfl | rfl <;> simp [Node.promises, call, done] at use
  | observed | promised | imported => contradiction

/-- Both omissions retain the t7 cleanup in the graph. Neither function
can reach it. Even a nonempty caller ceiling admits only empty traces. -/
theorem omitted (empty : Bool)
    (h : check (pin (.omitted empty)) (text (.omitted empty)) c cs ds g a = true) :
    ∃ caller owner file ref, Route (.omitted empty) g caller owner file ref ∧
      owner.edges = [] ∧ caller.edges = [(.function, ref)] ∧
      (∀ es, Trace g false owner es ∨ Trace g false caller es → es = []) ∧
      Trace g false file (Resource.labels .file) := by
  obtain ⟨caller, owner, file, ref, r⟩ := route (.omitted empty) h
  have done : owner.body = .defined signature none [] := r.action
  have v := (measured (measurements (.omitted empty)) h).2.1
  refine ⟨caller, owner, file, ref, r, ?_, ?_, ?_, .emit r.fileIn ?_ rfl⟩
  · simp [Node.edges, done]
  · simp [Node.edges, r.callerBody]
  · rintro es (walk | walk)
    · exact silent v r.target r.callerBody done walk (.inr rfl)
    · exact silent v r.target r.callerBody done walk (.inl rfl)
  · unfold Node.immediate
    rw [r.fileBody]
    exact List.mem_cons_self

private theorem empty_of_included {r : Row} (h : Included r []) : r = [] := by
  cases r with
  | nil => rfl
  | cons op _ => exact False.elim (List.not_mem_nil (h op List.mem_cons_self))

/-- Under an empty caller ceiling every passing assignment has empty
host projections at both functions. Non-host metadata may remain. -/
theorem empty_ceiling (h : check spareOffEmptyPin spareOffEmptyText c cs ds g a = true) :
    ∃ caller owner file ref, Route (.omitted true) g caller owner file ref ∧
      ∃ p r, (owner.key, p) ∈ a ∧ (caller.key, r) ∈ a ∧
        summaryAt g a ref = some (owner.summary p) ∧ (owner.summary p).effects = p ∧
        host p = [] ∧ host r = [] ∧ host (caller.summary r).effects = [] := by
  obtain ⟨caller, owner, file, ref, route⟩ := route (.omitted true) h
  have v := (measured (measurements (.omitted true)) h).2.1
  have site : Direct.CallsAt caller 0 ref := ⟨_, _, _, route.callerBody, List.mem_cons_self⟩
  obtain ⟨r, row, charged, upper⟩ := v.closed.nodes caller route.callerIn
  obtain ⟨p, raw, charge⟩ := (charged.2.2 _ site.edge).at_target v.shape route.target
  have absent : owner.body = .defined signature none [] := route.action
  have inferred : (owner.summary p).effects = p := by
    change effective owner.declared p = p
    unfold Node.declared
    rw [absent]
    rfl
  have bound : caller.declared = some [] := by
    unfold Node.declared
    rw [route.callerBody]
    rfl
  rw [inferred] at charge
  have none := upper [] (Option.mem_def.mpr bound)
  refine ⟨caller, owner, file, ref, route, p, r, raw, row,
    v.shape.summary_at.mpr ⟨owner, p, route.target, raw, rfl⟩, inferred, ?_, ?_, ?_⟩
  · exact empty_of_included fun op member =>
      none op (List.mem_filter.mpr ⟨charge op member, (List.mem_filter.mp member).2⟩)
  · exact empty_of_included none
  · change host (effective caller.declared r) = []
    rw [bound]
    exact empty_of_included fun _ member =>
      (host_ceiling (by decide +kernel : HostRow [])).mp member

/-- For each function key, exactly the conditional site forces the
singleton host projection across *all* passing assignments. The converse
uses actual accepting empty rows, even under the permissive ceiling. -/
theorem forced (s : Specimen) (k : Id)
    (key : k = (provider (pin s)).key ∨ k = (app (pin s)).key) :
    (∀ c cs ds g a, check (pin s) (text s) c cs ds g a = true →
      ∀ r, (k, r) ∈ a → host r = Resource.labels .file) ↔ hasDrop s = true := by
  cases s with
  | guarded =>
    refine ⟨fun _ => rfl, fun _ c cs ds g a h q member => ?_⟩
    have v := (measured (measurements .guarded) h).2.1
    obtain ⟨_, _, _, _, path, _, _, _, _, p, r, raw, row, _, _, _, hp, hr, _⟩ := guarded h
    rcases key with k | k
    · rw [k, ← path.ownerKey] at member
      exact v.shape.row_unique member raw ▸ hp
    · rw [k, ← path.callerKey] at member
      exact v.shape.row_unique member row ▸ hr
  | omitted empty =>
    refine ⟨fun all => ?_, by intro h; contradiction⟩
    have member : (k, []) ∈ rows (pin (.omitted empty)) [] [] := by
      rcases key with rfl | rfl
      · exact List.mem_cons_self
      · exact List.mem_cons_of_mem _ List.mem_cons_self
    have impossible := all _ _ _ _ _ (originals (.omitted empty)) [] member
    contradiction

-- Change the graph alone, then the graph and inventory together. Both
-- graphs are effect-valid on the same assignment in either direction.
theorem swap (present : Bool) :
    let s := if present then Specimen.guarded else .omitted false
    let p := pin s
    let t := text s
    let bound := Resource.labels .file
    let inv := inventory p present bound
    let other := inventory p (!present) bound
    let wrong := graph p (!present) bound
    let a := rows p bound bound
    check p t inv [] [provider p, app p] (graph p present bound) a = true ∧
    checkEffects wrong a = true ∧ Pinned.check p t inv [] wrong a = some false ∧
    compareSites (linesOf t) [] wrong other = true ∧ Pinned.check p t other [] wrong a = none := by
  cases present <;> decide +kernel

-- An empty or a surplus assignment gives the same effective caller host
-- projection under the permissive ceiling. The empty ceiling forbids the
-- surplus, but still permits non-host metadata passed through the call.
theorem assignments :
    let p := spareOffPin
    let q := spareOffEmptyPin
    let file := Resource.labels .file
    let g := graph p false file
    let quiet := rows p [] []
    let extra := rows p file file
    let meta := [Operation.computation "str_len" (by decide +kernel)]
    check p spareOffText (inventory p false file) [] [provider p, app p] g extra = true ∧
    (summaryAt g quiet (app p).key).map Summary.effects = some file ∧
    (summaryAt g extra (app p).key).map Summary.effects = some file ∧
    checkEffects g (rows p file []) = false ∧
    checkEffects (graph q false []) (rows q file file) = false ∧
    check q spareOffEmptyText (inventory q false []) [] [provider q, app q] (graph q false [])
      (rows q meta meta) = true := by
  decide +kernel

-- Omission does not excuse dropping the unused File node from the type
-- table, or adding a zero-cost action at the provider's return.
theorem unused :
    let p := spareOffEmptyPin
    let inv := inventory p false []
    let g := graph p false []
    let a := rows p [] []
    let missing := initial g.nodes.dropLast
    let action : Site := ⟨0, .invoke ⟨"extra", .callable, []⟩⟩
    let extra := { g with nodes := g.nodes.set 0 ⟨(provider p).key, .defined signature none [action]⟩ }
    Pinned.check p spareOffEmptyText inv [] missing a.dropLast = some true ∧
    check p spareOffEmptyText inv [] [provider p, app p] missing a.dropLast = false ∧
    Pinned.check p spareOffEmptyText inv [] extra a = some true ∧
    check p spareOffEmptyText inv [] [provider p, app p] extra a = false := by
  decide +kernel

end Vva.UnitEffects.Scoped.Spare
