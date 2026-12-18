import ScopedDrop

/-!
Static packet cleanup. Both input files have the same instructions, including
three probe drops at @1:1 and a fourth drop in another function. The graph
records all four. The tag test and branch occupy their own ordinals. This
model leaves active-tag and liveness evidence to the checker.
-/
namespace Vva.UnitEffects.Scoped.Variants
open Coverage Pinned.Fixture

private def probe : Framing.Function :=
  ⟨"probe", 3, true, none, [("", 8), ("", 1), ("", 7), ("", 3),
    ("", 3), ("", 9), ("", 0), ("", 3)],
    ["@1:1 tag-test-place 1 0 0", "@1:1 if 1", "@1:1 drop 0 variant 0 0",
     "@1:1 read 3 copy 0 variant 0 1", "@1:1 drop 0", "@1:1 return 3", "@1:1 else",
     "@1:1 drop 0", "@1:1 int 4 0", "@1:1 return 4", "@1:1 end"]⟩

private def borrow : Framing.Function :=
  ⟨"mutate_packet", 0, false, none, [("", 9), ("", 0)],
    ["@1:1 drop 0", "@1:1 unit 1", "@1:1 return 1"]⟩

private def layout (origin data last : String) : Framing.Layout :=
  ⟨origin, Framing.direct.types.take 7 ++ ["type \"PayloadBox\" box 3",
    "type \"Packet\" enum move\nvariant \"Data\"" ++ data ++
      "\nvariant \"End\"" ++ last ++ "\nendtype",
    "type \"PacketBorrow\" ref mut 8"], [probe, borrow]⟩

private def fields := " \"payload\" 7 \"tag\" 3"
def packet := layout "# expect: check" fields ""
def twin := layout "# synthetic" fields " \"payload\" 7"

set_option maxRecDepth 8192 in
theorem measurements : Framing.Measured packetPin packet ∧ Framing.Measured twinPin twin := by
  exact ⟨⟨by decide +kernel, rfl, rfl, rfl⟩, ⟨by decide +kernel, rfl, rfl, rfl⟩⟩

-- Independent candidates. The second function drops a reference to the
-- packet. Its descriptor must resolve the referent but contributes no edge.
private def inventory (p : UnitKey) (tag j : Nat) : Inventory :=
  let code : List Op := [.silent (.tagTest 1 0 0), .silent (.branch 1),
    .drop false 0 [.variant tag j], .silent (.copy 3 0 [.variant 0 1]), .drop false 0 [], .ret 3,
    .silent .otherwise, .drop false 0 [], .silent (.int 4 0), .ret 4, .silent .endBranch]
  ⟨p, [⟨"probe", 3, none, [8, 1, 7, 3, 3, 9, 0, 3], (code.map fun op => ("@1:1", op)).zipIdx⟩,
       ⟨"mutate_packet", 0, none, [9, 0],
        [(("@1:1", .drop false 0 []), 0), (("@1:1", .unit 1), 1), (("@1:1", .ret 1), 2)]⟩]⟩

private def claims (p : UnitKey) (tag j k : Nat) : List FieldDrop.Claim :=
  let t := Cleanup.key p
  [⟨⟨"probe", 2, false, 0, [.variant tag j]⟩, t k⟩,
   ⟨⟨"probe", 4, false, 0, []⟩, t 8⟩, ⟨⟨"probe", 7, false, 0, []⟩, t 8⟩,
   ⟨⟨"mutate_packet", 0, false, 0, []⟩, t 9⟩]

private def owner (p : UnitKey) : Decl :=
  ⟨0, ⟨p, "probe", .function⟩, "(t8:Packet)->t3:i64"⟩
private def helper (p : UnitKey) : Decl :=
  ⟨1, ⟨p, "mutate_packet", .function⟩, "(t9:PacketBorrow)->t0:()"⟩
private def decls (p : UnitKey) := [owner p, helper p]

private def graph (p : UnitKey) (vs : List (List Nat)) (k : Nat) : Graph :=
  let t := Cleanup.key p
  initial ([⟨(owner p).key, .defined (owner p).signature none
              [⟨2, .drop (t k)⟩, ⟨4, .drop (t 8)⟩, ⟨7, .drop (t 8)⟩]⟩,
            ⟨(helper p).key, .defined (helper p).signature none [⟨0, .drop (t 9)⟩]⟩] ++
    ((List.range 7).map fun i => ⟨t i, .cleanup [] .scalar⟩) ++
    [⟨t 7, .cleanup [] (.box (t 3))⟩,
     ⟨t 8, .cleanup [] (.enumeration (vs.map (List.map t)))⟩,
     ⟨t 9, .cleanup [] (.ref (t 8))⟩])

private def rows (p : UnitKey) : Assignment :=
  (decls p).map (fun d => (d.key, [])) ++
    (List.range 10).map fun i => (Cleanup.key p i, [])

private def single := [[7, 3], []]
private def both := [[7, 3], [7]]
private def acceptedGraph (p : UnitKey) (text : String) (g : Graph) :=
  check p text (inventory p 0 0) (claims p 0 0 7) (decls p) g (rows p)

theorem originals :
    acceptedGraph packetPin packetText (graph packetPin single 7) = true ∧
    acceptedGraph twinPin twinText (graph twinPin both 7) = true := by
  decide +kernel

-- These are separate, unpinned texts. Their drop projections and graph
-- descriptors agree in isolation. The stored checker also checks the read
-- and the active tag, and rejects each text for the reason in the runner.
private def splitPacket := layout "# expect: check" " \"payload\" 7" " \"tag\" 3"
private def relocated := layout "# expect: check" "" fields
def packetBoundary := splitPacket.rows
def packetRetag := relocated.rows.set 26 "@1:1 drop 0 variant 1 0"
def twinRetag := twin.rows.set 26 "@1:1 drop 0 variant 1 0"

private def staticOnly (p : UnitKey) (lines : List String) (tag : Nat) (g : Graph) :=
  gate p lines (inventory p tag 0) (compareSites lines (claims p tag 0 7) g)

private def selected (l : Framing.Layout) (tag j : Nat) :=
  dropIndex l.types probe.block.locals 0 [.variant tag j]

-- packet-boundary. Move t3 to End. Every ordered edge, target, action,
-- effect and operand survives, including the projected slot 0 of Data.
theorem packet_boundary :
    let p := packetPin
    let g := graph p [[7], [3]] 7
    let base := graph p single 7
    g.nodes.map Node.edges = base.nodes.map Node.edges ∧
    TypedDrop.inventory g = TypedDrop.inventory base ∧ checkEffects g (rows p) = true ∧
    selected packet 0 0 = some 7 ∧ selected splitPacket 0 0 = some 7 ∧
    Cleanup.Exact p splitPacket.types g ∧ ¬ Cleanup.Exact p packet.types g ∧
    staticOnly p packetBoundary 0 g = some true ∧
    Pinned.check p packetText (inventory p 0 0) (claims p 0 0 7) g (rows p) = some false ∧
    acceptedGraph p packetText g = false := by
  decide +kernel

-- In both retags the changed claim erases to the complete original action
-- list. It fails after a correct scan. Supplying a matching inventory too
-- fails the scan itself, before either graph verdict.
private def retag (p : UnitKey) (text : String) (base g : Graph) : Prop :=
  let inv := inventory p 0 0
  let forged := inventory p 1 0
  let cs := claims p 1 0 7
  g.nodes.map Node.edges = base.nodes.map Node.edges ∧
  TypedDrop.inventory g = TypedDrop.inventory base ∧
  cs.map (FieldDrop.Claim.erase p) = TypedDrop.inventory g ∧
  checkEffects g (rows p) = true ∧
  Pinned.check p text inv cs g (rows p) = some false ∧
  Pinned.check p text forged cs g (rows p) = none ∧
  check p text inv cs (decls p) g (rows p) = false ∧
  check p text forged cs (decls p) g (rows p) = false

-- packet-retag. Even moving both fields to the other tag, and changing
-- the projection to agree, leaves every flat edge in place.
theorem packet_retag :
    let p := packetPin
    let g := graph p [[], [7, 3]] 7
    selected packet 1 0 = none ∧ selected relocated 1 0 = some 7 ∧
    Cleanup.Exact p relocated.types g ∧ ¬ Cleanup.Exact p packet.types g ∧
    staticOnly p packetRetag 1 g = some true ∧
    compareSites (linesOf packetText) (claims p 1 0 7) g (inventory p 1 0) = false ∧
    retag p packetText (graph p single 7) g := by
  unfold retag
  decide +kernel

-- twin-retag. Only the operand changes. The original type table, exact
-- cleanup bodies and both static selections agree on the same t7 Box.
theorem twin_retag :
    let p := twinPin
    let g := graph p both 7
    selected twin 0 0 = some 7 ∧ selected twin 1 0 = some 7 ∧
    Exact p twin.types (twin.functions.map Framing.Function.block) (decls p) g ∧
    staticOnly p twinRetag 1 g = some true ∧
    compareSites (linesOf twinText) (claims p 1 0 7) g (inventory p 1 0) = true ∧
    retag p twinText g g := by
  unfold retag
  decide +kernel

variable {c : Inventory} {cs : List FieldDrop.Claim} {ds : List Decl}
  {g : Graph} {a : Assignment}

/-- Both arms have a whole drop of the same packet. The next type slot,
four physical rows later, is a reference dropped by another function.
All three sites have identical text. Neither arm is presumed to execute. -/
theorem packet_binding (h : check packetPin packetText c cs ds g a = true) :
    (linesOf packetText)[11]? = some "variant \"Data\" \"payload\" 7 \"tag\" 3" ∧
    (linesOf packetText)[12]? = some "variant \"End\"" ∧
    (linesOf packetText)[14]? = some "type \"PacketBorrow\" ref mut 8" ∧
    (linesOf packetText)[28]? = some "@1:1 drop 0" ∧
    (linesOf packetText)[31]? = some "@1:1 drop 0" ∧
    (linesOf packetText)[39]? = some "@1:1 drop 0" ∧
    ∃ n m first second third parent refs borrowNode ref,
      n ∈ g.nodes ∧ n.key = ⟨packetPin, "probe", .function⟩ ∧
      m ∈ g.nodes ∧ m.key = ⟨packetPin, "mutate_packet", .function⟩ ∧
      TypedDrop.DropsAt n 4 false first ∧ Resolves g first parent ∧
      TypedDrop.DropsAt n 7 false second ∧ Resolves g second parent ∧
      TypedDrop.DropsAt m 0 false third ∧ Resolves g third borrowNode ∧
      g.node (Cleanup.key packetPin 8) = some parent ∧
      parent.body = .cleanup [] (.enumeration refs) ∧
      refs.map (List.map g.resolve) =
        [[some (Cleanup.key packetPin 7), some (Cleanup.key packetPin 3)], []] ∧
      g.node (Cleanup.key packetPin 9) = some borrowNode ∧
      borrowNode.body = .cleanup [] (.ref ref) ∧ Resolves g ref parent ∧
      borrowNode.edges = [] := by
  obtain ⟨left, _, n, first, i, _, parent, own, one, _, s₁, _, _, _, r₁, _, enum⟩ :=
    drop measurements.1 h (i := 0) (f := probe) (j := 4)
      (line := "@1:1 drop 0") (loc := "@1:1") (conditional := false)
      (root := 0) (path := []) rfl rfl rfl
  obtain ⟨right, _, other, second, j, _, again, alt, two, _, s₂, _, _, _, r₂, _, same⟩ :=
    drop measurements.1 h (i := 0) (f := probe) (j := 7)
      (line := "@1:1 drop 0") (loc := "@1:1") (conditional := false)
      (root := 0) (path := []) rfl rfl rfl
  obtain ⟨later, _, m, third, k, _, borrowNode, aux, three, _, s₃, _, _, _, r₃, _, pointer⟩ :=
    drop measurements.1 h (i := 1) (f := borrow) (j := 0)
      (line := "@1:1 drop 0") (loc := "@1:1") (conditional := false)
      (root := 0) (path := []) rfl rfl rfl
  have firstSlot : some 8 = some i := one
  have secondSlot : some 8 = some j := two
  have thirdSlot : some 9 = some k := three
  cases Option.some.inj firstSlot
  cases Option.some.inj secondSlot
  cases Option.some.inj thirdSlot
  have ownerEq := own.only other alt.present (alt.target.trans (alt.key.trans own.key.symm))
  have nodeEq := enum.only again same.present same.target
  subst other again
  obtain ⟨refs, body, keys⟩ := shape_at enum (ty := .enumeration single) rfl
  obtain ⟨ref, shape, resolved⟩ := shape_at pointer (ty := .ref 8) rfl
  rw [(measured measurements.1 h).1] at left right later ⊢
  refine ⟨rfl, rfl, rfl, left, right, later, n, m, first, second, third, parent, refs,
    borrowNode, ref, own.present, own.target.trans own.key, aux.present, aux.target.trans aux.key,
    s₁, r₁, s₂, r₂, s₃, r₃, enum.found, body, keys,
    pointer.found, shape, ⟨enum.present, ?_⟩, ?_⟩
  · rw [enum.target]
    exact resolve_found resolved
  · rw [Node.edges, shape]
    rfl

/-- The two raw positions can be different aliases. Both reach the same
unique Box. Only tag 0, field 0 can justify the projected instruction. -/
theorem twin_binding (h : check twinPin twinText c cs ds g a = true) :
    (linesOf twinText)[26]? = some "@1:1 drop 0 variant 0 0" ∧
    ∃ n ∈ g.nodes, n.key = ⟨twinPin, "probe", .function⟩ ∧
    ∃ act parent refs data last a₀ a₁ child,
      TypedDrop.DropsAt n 2 false act ∧
      (∀ claim, claim ∈ cs ∧ claim.drop.position = ("probe", 2) ↔
        claim = ⟨⟨"probe", 2, false, 0, [.variant 0 0]⟩, act⟩) ∧
      g.node (Cleanup.key twinPin 8) = some parent ∧
      parent.body = .cleanup [] (.enumeration refs) ∧
      refs[0]? = some data ∧ data[0]? = some a₀ ∧
      refs[1]? = some last ∧ last[0]? = some a₁ ∧
      parent.edges[0]? = some (.cleanup, a₀) ∧ parent.edges[2]? = some (.cleanup, a₁) ∧
      Resolves g a₀ child ∧ Resolves g a₁ child ∧ Resolves g act child ∧
      g.node (Cleanup.key twinPin 7) = some child ∧
      ∃ slot, child.body = .cleanup [] (.box slot) ∧
        g.resolve slot = some (Cleanup.key twinPin 3) := by
  obtain ⟨physical, _, n, member, key, act, name, idx, parent, k, child, row, site, retained,
      pos, walk, _, reaches, _, bound⟩ :=
    ordered_drop measurements.2 h (i := 0) (f := probe) (j := 2)
      (line := "@1:1 drop 0 variant 0 0") (loc := "@1:1") (conditional := false) (root := 0)
      (path := [.variant 0 0]) rfl rfl rfl
  have localSlot : some ("", 8) = some (name, idx) := pos
  cases Option.some.inj localSlot
  obtain ⟨_, _, root⟩ := walk.start
  obtain ⟨refs, data, a₀, _, body, tag₀, field₀, first, _, toBox, finish⟩ :=
    walk.variantStep (vs := both) (fs := [7, 3]) (next := 7) rfl rfl rfl
  cases finish
  have shape := shape_at root (ty := .enumeration both) rfl
  obtain ⟨_, last, a₁, same, tag₁, field₁, second, resolved⟩ :=
    FieldDrop.Matches.variant (parent := parent) shape (tag := 1) (fs := [7])
      (j := 0) (k := 7) rfl rfl
  rw [body] at same
  cases same
  refine ⟨physical, n, member, key, act, parent, refs, data, last, a₀, a₁, child,
    (site false act).mpr ⟨rfl, rfl⟩, retained.resolve_left (by simp), root.found, body,
    tag₀, field₀, tag₁, field₁, first, second, toBox, ⟨bound.present, ?_⟩, reaches, bound.found,
    shape_at bound (ty := .box 3) rfl⟩
  rw [bound.target]
  exact resolve_found resolved

-- The second field of Data exists but selects t3. Rekeying the action
-- repairs that local comparison only when the scan is bypassed.
theorem positions :
    let p := packetPin
    let base := graph p single 7
    let rekey := graph p single 3
    let inv := inventory p 0 0
    let changed := claims p 0 1 3
    selected packet 1 0 = none ∧ selected packet 2 0 = none ∧
    selected packet 0 2 = none ∧ selected packet 0 1 = some 3 ∧
    (∀ pair ∈ [(1, 0), (2, 0), (0, 2), (0, 1)],
      let cs := claims p pair.1 pair.2 7
      cs.map (FieldDrop.Claim.erase p) = TypedDrop.inventory base ∧
      compareSites (linesOf packetText) cs base (inventory p pair.1 pair.2) = false ∧
      Pinned.check p packetText inv cs base (rows p) = some false) ∧
    checkEffects rekey (rows p) = true ∧
    compareSites (linesOf packetText) changed rekey (inventory p 0 1) = true ∧
    Pinned.check p packetText inv changed rekey (rows p) = some false ∧
    Pinned.check p packetText (inventory p 0 1) changed rekey (rows p) = none := by
  decide +kernel

-- Data ends before field 2. Only End field 0 owns flat edge 2.
-- Compare candidates in isolation before the fixed scan rejects both.
theorem twin_offset :
    let p := twinPin
    let g := graph p both 7
    let lines := linesOf twinText
    let dataClaims := claims p 0 2 7
    let endClaims := claims p 1 0 7
    let dataInv := inventory p 0 2
    let endInv := inventory p 1 0
    FieldDrop.offset both 0 2 = 2 ∧ FieldDrop.offset both 1 0 = 2 ∧
    both.flatten[2]? = some 7 ∧
    (g.node (Cleanup.key p 8)).bind (fun n => n.edges[2]?) = some (.cleanup, Cleanup.key p 7) ∧
    selected twin 0 2 = none ∧ selected twin 1 0 = some 7 ∧
    compareSites lines dataClaims g dataInv = false ∧
    compareSites lines endClaims g endInv = true ∧
    gate p lines dataInv (fun _ => true) = none ∧
    gate p lines endInv (fun _ => true) = none ∧
    Pinned.check p twinText dataInv dataClaims g (rows p) = none ∧
    Pinned.check p twinText endInv endClaims g (rows p) = none := by
  decide +kernel

-- An extra empty tag has no flat edges. Deleting a repeated field can
-- preserve the edge set. Reordering or relocating fields fails as well.
theorem payloads :
    let p := packetPin
    let u := twinPin
    let extra := graph p [[7, 3], [], []] 7
    let lost := graph u single 7
    extra.nodes.map Node.edges = (graph p single 7).nodes.map Node.edges ∧
    (∀ g ∈ [extra, graph p [[3, 7], []] 7, graph p [[], [7, 3]] 7],
      checkEffects g (rows p) = true ∧ ¬ Cleanup.Exact p packet.types g ∧
      acceptedGraph p packetText g = false) ∧
    checkEffects lost (rows u) = true ∧ ¬ Cleanup.Exact u twin.types lost ∧
    acceptedGraph u twinText lost = false := by
  decide +kernel

private def via (first second referent : Nat) : Graph :=
  let t := Cleanup.key twinPin
  let left : Id := ⟨twinPin, "data", .cleanup⟩
  let right : Id := ⟨twinPin, "end", .cleanup⟩
  let g := graph twinPin both 7
  let nodes := g.nodes.map fun n =>
    if n.key = t 8 then { n with body := .cleanup [] (.enumeration [[left, t 3], [right]]) }
    else if n.key = t 9 then { n with body := .cleanup [] (.ref (t referent)) }
    else n
  { g with nodes, aliases := (left, t first) :: (right, t second) :: g.aliases }

/-- Even the other variant and the borrow's non-owning reference matter. -/
theorem aliases :
    let good := via 7 7 8
    let conflict := { good with aliases := good.aliases ++
      [(⟨twinPin, "end", .cleanup⟩, Cleanup.key twinPin 3)] }
    acceptedGraph twinPin twinText good = true ∧
    Cleanup.Exact twinPin twin.types conflict ∧ checkEffects conflict (rows twinPin) = false ∧
    acceptedGraph twinPin twinText conflict = false ∧
    ∀ g ∈ [via 3 7 8, via 7 3 8, via 7 7 7],
      g.nodes.map Node.edges = good.nodes.map Node.edges ∧
      checkEffects g (rows twinPin) = true ∧ ¬ Cleanup.Exact twinPin twin.types g ∧
      acceptedGraph twinPin twinText g = false := by
  decide +kernel

-- The scan also compares silent instructions and the non-unit result.
-- Replacing the guard does not change any drop operand. The bytes still
-- fall outside the authorized measurement even with coordinated evidence.
theorem framing :
    let p := twinPin
    let g := graph p both 7
    let inv := inventory p 0 0
    let cs := claims p 0 0 7
    (∀ edit ∈ [twin.rows.set 24 "@1:1 tag-test-place 1 1 0",
        twin.rows.set 27 "@1:1 read 3 copy 0 variant 1 0",
        twin.rows.set 15 "fn \"probe\" 1 0"],
      compareSites edit cs g inv = true ∧ gate p edit inv (fun _ => true) = none) ∧
    Pinned.check p (Framing.render twinRetag) (inventory p 1 0) (claims p 1 0 7) g (rows p) =
      none := by
  decide +kernel

theorem grammar :
    (∀ suffix ∈ ["variant", "variant 0", "variant x 1", "variant 0 x",
         "variant 0 0 field", "variant 0 0 1", "variant 0 0 index 1"],
      parseLine [] ("@1:1 drop 0 " ++ suffix) = none) ∧
    parseLine [] "@1:1 drop 0 field 1 variant 2 3 field 4" =
      some ("@1:1", .drop false 0 [.field 1, .variant 2 3, .field 4]) ∧
    dropIndex packet.types [8] 0 [.field 0] = none ∧
    dropIndex packet.types [8] 0 [.variant 0 0, .field 0] = none ∧
    dropIndex Framing.field.types [9] 0 [.variant 0 0] = none ∧
    cleanupType "type \"E\" enum move\nvariant \"A\"\nvariant \"B\" \"x\" 3\nendtype" =
      some (.enumeration [[], [3]]) ∧
    (∀ suffix ∈ ["variant \"A\"", "variant \"A\" \"x\"\nendtype", "endtype\nendtype",
        "variant \"A\" \"x\" a\nendtype", "type \"File\" file\nendtype"],
      cleanupType ("type \"E\" enum move\n" ++ suffix) = none) ∧
    (readTable (packet.rows.eraseIdx 13)).isNone = true ∧
    (readTable (packet.rows.eraseIdx 10)).isNone = true := by
  decide +kernel

end Vva.UnitEffects.Scoped.Variants
