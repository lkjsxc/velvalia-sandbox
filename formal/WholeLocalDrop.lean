import ScopedDrop

/-!
Two measurements of direct.vvair without the provider's authority row.
Only the opcode at provider::release instruction zero changes. The caller
still has a ceiling, so checking its effective row alone would miss a lost
charge. Follow the resolved call and cleanup into both raw host rows.
-/
namespace Vva.UnitEffects.Scoped.WholeLocal
open Coverage Pinned.Fixture

def pin (conditional : Bool) := if conditional then inferredIfPin else inferredPin
def text (conditional : Bool) := if conditional then inferredIfText else inferredText
def dropLine (conditional : Bool) := if conditional then "@8 drop-if 0" else "@8 drop 0"

private def release (conditional : Bool) : Framing.Function :=
  { Framing.direct.functions[0] with
    bound := none, code := [dropLine conditional, "@9 unit 1", "@10 return 1"] }

def layout (conditional : Bool) : Framing.Layout :=
  { Framing.direct with functions := [release conditional, Framing.direct.functions[1]] }

set_option maxRecDepth 4096 in
theorem pair :
    inferredPin.principal = directPin.principal ∧ inferredIfPin.principal = directPin.principal ∧
    inferredPin.identity ≠ inferredIfPin.identity ∧
    linesOf inferredText = (linesOf directText).eraseIdx 11 ∧
    linesOf inferredIfText = (linesOf inferredText).set 13 "@8 drop-if 0" := by
  exact ⟨rfl, rfl, by decide +kernel, rfl, rfl⟩

set_option maxRecDepth 4096 in
theorem measurements (conditional : Bool) :
    Framing.Measured (pin conditional) (layout conditional) := by
  cases conditional <;> exact ⟨by decide +kernel, rfl, rfl, rfl⟩

-- Keep the original signatures, numeric function order and type table.
-- The independent graph and inventory do not read the measured text.
def provider (p : UnitKey) : Decl :=
  { Fixture.provider with key := ⟨p, "provider::release", .function⟩ }

def app (p : UnitKey) : Decl :=
  { Fixture.app with key := ⟨p, "app::close", .function⟩ }

def inventory (p : UnitKey) (conditional : Bool) : Inventory :=
  ⟨p, [⟨"provider::release", 0, none, [7, 0],
    [(("@8", .drop conditional 0 []), 0), (("@9", .unit 1), 1), (("@10", .ret 1), 2)]⟩,
    Coverage.Fixture.direct.bodies[1]]⟩

def decoded (p : UnitKey) (conditional : Bool) : TypedDrop.Decoded :=
  { TypedDrop.Fixture.decoded with scope := p, drops := [⟨"provider::release", 0, 0, conditional⟩] }

private def candidate (p : UnitKey) (conditional : Bool) (callee cleanup : Id)
    (bound : Option Row) : Graph :=
  let g := Direct.Fixture.graphFor p callee
  let action := if conditional then Action.dropIf cleanup else Action.drop cleanup
  let d := provider p
  { g with nodes := g.nodes.set 0 ⟨d.key, .defined d.signature bound [⟨0, action⟩]⟩ }

def graph (p : UnitKey) (conditional : Bool) (bound : Option Row := none) : Graph :=
  candidate p conditional (provider p).key (Cleanup.key p 7) bound

theorem originals (conditional : Bool) :
    let p := pin conditional
    check p (text conditional) (inventory p conditional) [] [provider p, app p]
      (graph p conditional) (Direct.Fixture.rowsFor p) = true := by
  cases conditional <;> decide +kernel

variable {conditional : Bool} {c : Inventory} {cs : List FieldDrop.Claim} {ds : List Decl}
  {g : Graph} {a : Assignment}

-- Both spellings go through the primitive reader. No retained aggregate
-- claim can identify the mode on this route.
set_option maxRecDepth 4096 in
theorem roots (h : check (pin conditional) (text conditional) c cs ds g a = true) :
    c = inventory (pin conditional) conditional ∧ cs = [] ∧
    extract (linesOf (text conditional)) c = some (.roots (decoded (pin conditional) conditional)) := by
  obtain ⟨_, scope, covered, _, _, d, read, ok⟩ := Pinned.accepted (accepted h).1
  have same : c = inventory (pin conditional) conditional := by
    have other := Pinned.accepted (accepted (originals conditional)).1
    have bodies := covered.bodies_eq other.2.2.1
    cases c
    exact congr (congrArg Inventory.mk scope) bodies
  have parsed : extract (linesOf (text conditional)) c =
      some (.roots (decoded (pin conditional) conditional)) := by
    rw [same]
    cases conditional <;> rfl
  cases Option.some.inj (parsed.symm.trans read)
  exact ⟨same, List.isEmpty_iff.mp ok.1, parsed⟩

/-- The caller charges the provider's inferred host effects before applying
its own ceiling. Neither raw row is assumed minimal. -/
def Inherited (g : Graph) (a : Assignment) (caller owner : Node) (ref : Id) : Prop :=
  owner.declared = none ∧ caller.declared = some (Resource.labels .file) ∧
  Trace g false owner (Resource.labels .file) ∧ Trace g false caller (Resource.labels .file) ∧
  ∃ p r, (owner.key, p) ∈ a ∧ (caller.key, r) ∈ a ∧
    summaryAt g a ref = some (owner.summary p) ∧ (owner.summary p).effects = p ∧
    Included (host p) r ∧ host p = Resource.labels .file ∧ host r = Resource.labels .file ∧
    host (caller.summary r).effects = Resource.labels .file

private theorem singleton_host {r : Row} {op : Operation} (sorted : Canonical r)
    (lower : Included [op] (host r)) (upper : Included (host r) [op]) :
    host r = [op] := by
  have order : Canonical (host r) := sorted.filter Operation.host
  have found := lower op List.mem_cons_self
  generalize host r = xs at found upper order ⊢
  rcases xs with _ | ⟨x, _ | ⟨y, ys⟩⟩
  · contradiction
  · rw [List.mem_singleton.mp found]
  · have lt := (List.pairwise_cons.mp order).1 y List.mem_cons_self
    rw [List.mem_singleton.mp (upper x List.mem_cons_self),
      List.mem_singleton.mp (upper y (List.mem_cons_of_mem _ List.mem_cons_self))] at lt
    exact False.elim (String.lt_irrefl _ lt)

theorem inherited {caller owner : Node} {ref : Id}
    (v : Valid g a) (present : caller ∈ g.nodes) (site : Direct.CallsAt caller 0 ref)
    (target : Resolves g ref owner) (absent : owner.declared = none)
    (declared : caller.declared = some (Resource.labels .file))
    (walk : Trace g false owner (Resource.labels .file)) : Inherited g a caller owner ref := by
  have callTrace : Trace g false caller (Resource.labels .file) :=
    .descend present site.edge target walk
  obtain ⟨r, row, charged, bound⟩ := v.closed.nodes caller present
  obtain ⟨p, raw, charge⟩ := (charged.2.2 _ site.edge).at_target v.shape target
  have inferred : (owner.summary p).effects = p := by
    change effective owner.declared p = p
    rw [absent]
    rfl
  rw [inferred] at charge
  have lower := walk_effects_bounded v.shape v.closed walk raw
  rw [inferred] at lower
  have upper := bound _ (Option.mem_def.mpr declared)
  have included : Included (host p) (host r) :=
    fun op h => List.mem_filter.mpr ⟨charge op h, (List.mem_filter.mp h).2⟩
  obtain ⟨_, raw', providerLegal⟩ := (v.shape.nodes owner target.1).2.2
  obtain ⟨_, row', callerLegal⟩ := (v.shape.nodes caller present).2.2
  cases v.shape.row_unique raw raw'
  cases v.shape.row_unique row row'
  refine ⟨absent, declared, walk, callTrace, p, r, raw, row,
    v.shape.summary_at.mpr ⟨owner, p, target, raw, rfl⟩, inferred, charge,
    singleton_host providerLegal.2.1 lower (fun op h => upper op (included op h)),
    singleton_host callerLegal.2.1 (fun op h => included op (lower op h)) upper,
    singleton_host callerLegal.2.2.1 (walk_effects_bounded v.shape v.closed callTrace row) ?_⟩
  change Included (host (effective caller.declared r)) (Resource.labels .file)
  rw [declared]
  exact fun _ h => (host_ceiling (by decide +kernel : HostRow (Resource.labels .file))).mp h

private theorem only_call {n : Node} {j : Nat} {ref : Id} (v : Valid g a)
    (present : n ∈ g.nodes) (site : Direct.CallsAt n j ref) :
    ∀ other, Direct.CallsAt n j other ↔ other = ref := by
  intro other
  refine ⟨?_, by rintro rfl; exact site⟩
  obtain ⟨_, _, legal⟩ := (v.shape.nodes n present).2.2
  obtain ⟨_, _, _, body, first⟩ := site
  rintro ⟨_, _, _, eq, second⟩
  rw [body] at eq
  cases eq
  unfold Node.Legal at legal
  rw [body] at legal
  obtain ⟨_, _, _, _, _, _, unique, _⟩ := legal
  cases unique_key unique first second rfl
  rfl

/-- For either measured file, start with any accepting evidence. The scoped
target of the caller's instruction zero owns the only drop at its own zero.
Both references may be aliases. The event comes from the t7 File body. -/
theorem caller_effect (conditional : Bool)
    (h : check (pin conditional) (text conditional) c cs ds g a = true) :
    cs = [] ∧ (linesOf (text conditional))[21]? = some "@18 call 1 0 0" ∧
    (linesOf (text conditional))[13]? = some (dropLine conditional) ∧
    (linesOf (text conditional))[11]? = some "local \"owned\" 7 let" ∧
    (linesOf (text conditional))[9]? = some "type \"File\" file" ∧
    ∃ caller owner file callRef dropRef,
      caller.key = (app (pin conditional)).key ∧
      (∀ ref, Direct.CallsAt caller 0 ref ↔ ref = callRef) ∧
      Resolves g callRef owner ∧ owner.key = (provider (pin conditional)).key ∧
      (∀ mode ref, TypedDrop.DropsAt owner 0 mode ref ↔ mode = conditional ∧ ref = dropRef) ∧
      Resolves g dropRef file ∧ file.key = Cleanup.key (pin conditional) 7 ∧
      file.body = .cleanup [] (.resource .file) ∧ Inherited g a caller owner callRef := by
  have m := measurements conditional
  let f := Framing.direct.functions[1]
  obtain ⟨callLine, t, _, _, owner, pos, _, _, _, _, binding, caller, present, appKey,
      callRef, callSite, _, target⟩ :=
    call m h (i := 1) (f := f) (j := 0) (line := "@18 call 1 0 0") (loc := "@18")
      (dst := 1) (k := 0) (arg := 0) (name := "provider::release") rfl rfl rfl
  have callee : t = release conditional := Option.some.inj pos.symm
  subst t
  obtain ⟨line, _, other, dropRef, k, row, file, ownerBound, selected, _, site, _, only,
      _, reached, physical, cleanup⟩ :=
    drop m h (i := 0) (f := release conditional) (j := 0) (line := dropLine conditional)
      (loc := "@8") (conditional := conditional) (root := 0) (path := []) rfl rfl
      (by cases conditional <;> rfl)
  have same := binding.only other ownerBound.present
    (ownerBound.target.trans (ownerBound.key.trans binding.key.symm))
  subst other
  have seven : some 7 = some k := selected
  cases Option.some.inj seven
  have ty : some "type \"File\" file" = some row := cleanup.slot
  cases Option.some.inj ty
  have body := shape_at cleanup (ty := .leaf .file) rfl
  obtain ⟨_, other, _, callerBound, _⟩ := actions m h (i := 1) (f := f) rfl
  cases callerBound.only caller present (appKey.trans callerBound.key.symm)
  have valid := (measured m h).2.1
  refine ⟨(roots h).2.1, callLine, line, ?_, physical 0 _ rfl, _, owner, file, callRef, dropRef,
    appKey, only_call valid present callSite,
    target, binding.target.trans binding.key,
    fun mode ref => ⟨only mode ref, by rintro ⟨rfl, rfl⟩; exact site⟩,
    reached, cleanup.target, body, inherited valid present callSite target
      binding.declared callerBound.declared (.descend target.1 site.edge reached
        (.emit reached.1 ?_ rfl))⟩
  · rw [(measured m h).1]
    rfl
  · unfold Node.immediate
    rw [body]
    exact List.mem_cons_self

-- The wrong action preserves every edge and charge. Supplying a matching
-- inventory passes the isolated comparison but fails the physical scan.
-- Even a claim with the right place and opcode is extraneous on this route.
theorem mode_change (conditional : Bool) :
    let p := pin conditional
    let t := text conditional
    let inv := inventory p conditional
    let other := inventory p (!conditional)
    let g := graph p conditional
    let flipped := graph p (!conditional)
    let a := Direct.Fixture.rowsFor p
    let l := layout conditional
    let extra : FieldDrop.Claim := ⟨⟨"provider::release", 0, conditional, 0, []⟩, Cleanup.key p 7⟩
    g.nodes.map Node.edges = flipped.nodes.map Node.edges ∧ checkEffects flipped a = true ∧
    ¬ Exact p l.types (l.functions.map Framing.Function.block) [provider p, app p] flipped ∧
    Pinned.check p t inv [] flipped a = some false ∧
    compareSites (linesOf t) [] flipped other = true ∧
    Pinned.check p t other [] flipped a = none ∧
    Pinned.check p (text (!conditional)) other [] flipped a = none ∧
    Pinned.check p t inv [extra] g a = some false := by
  cases conditional <;> decide +kernel

-- Restoring the old provider ceiling preserves the effects but disagrees
-- with the actual declaration. Removing the caller charge leaves its
-- effective host row unchanged, yet violates closure along the call.
-- Extra non-host metadata is allowed if the caller also carries it.
theorem charges (conditional : Bool) :
    let p := pin conditional
    let t := text conditional
    let inv := inventory p conditional
    let g := graph p conditional
    let restored := graph p conditional (some (Resource.labels .file))
    let a := Direct.Fixture.rowsFor p
    let missing := a.set 1 ((app p).key, [])
    let rich := Resource.labels .file ++ [.computation "str_len" (by decide +kernel)]
    let extra := a.set 0 ((provider p).key, rich)
    Pinned.check p t inv [] restored a = some true ∧
    check p t inv [] [provider p, app p] restored a = false ∧
    checkEffects (graph p conditional (some [])) a = false ∧
    checkEffects g (a.set 0 ((provider p).key, [])) = false ∧
    (summaryAt g missing (app p).key).map Summary.effects = some (Resource.labels .file) ∧
    checkEffects g missing = false ∧ checkEffects g extra = false ∧
    check p t inv [] [provider p, app p] g (extra.set 1 ((app p).key, rich)) = true := by
  cases conditional <;> decide +kernel

private def via (p : UnitKey) (conditional : Bool) (callee cleanup : Id) : Graph :=
  let callRef : Id := ⟨p, "callee", .function⟩
  let dropRef : Id := ⟨p, "cleanup", .cleanup⟩
  let g := candidate p conditional callRef dropRef none
  { g with aliases := (callRef, callee) :: (dropRef, cleanup) :: g.aliases }

-- Keep both raw references fixed. Redirect each separately to a valid
-- node. Neither redirection needs to change any assigned row.
theorem aliases (conditional : Bool) :
    let p := pin conditional
    let t := text conditional
    let inv := inventory p conditional
    let a := Direct.Fixture.rowsFor p
    let good := via p conditional (provider p).key (Cleanup.key p 7)
    let self := via p conditional (app p).key (Cleanup.key p 7)
    let scalar := via p conditional (provider p).key (Cleanup.key p 6)
    check p t inv [] [app p, provider p] good a = true ∧
    ∀ wrong ∈ [self, scalar], checkEffects wrong a = true ∧
      Pinned.check p t inv [] wrong a = some false := by
  cases conditional <;> decide +kernel

end Vva.UnitEffects.Scoped.WholeLocal
