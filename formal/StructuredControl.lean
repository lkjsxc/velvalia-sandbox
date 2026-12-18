namespace StructuredControl

inductive Op where
  | if_ | else_ | end | loop
  | break (depth : Nat)
  | continue (depth : Nat)
  | stop | plain
  deriving DecidableEq

structure Mark (ops : List Op) (op : Op) where
  pc : Nat
  row : ops[pc]? = some op

inductive Source (ops : List Op) where
  | if_ (mark : Mark ops .if_)
  | else_ (mark : Mark ops .else_)
  | backedge (mark : Mark ops .end)
  | break {depth : Nat} (mark : Mark ops (.break depth))
  | continue {depth : Nat} (mark : Mark ops (.continue depth))

def Source.pc : Source ops → Nat
  | .if_ mark => mark.pc
  | .else_ mark => mark.pc
  | .backedge mark => mark.pc
  | .break mark => mark.pc
  | .continue mark => mark.pc

theorem source_not_plain (source : Source ops) : ops[source.pc]? ≠ some .plain := by
  cases source <;> simp [Source.pc, Mark.row]

inductive Target (ops : List Op) where
  | elseBody (mark : Mark ops .else_)
  | afterEnd (mark : Mark ops .end)
  | loopBody (mark : Mark ops .loop)

def Target.anchor : Target ops → Nat
  | .elseBody mark => mark.pc
  | .afterEnd mark => mark.pc
  | .loopBody mark => mark.pc

structure Jump (ops : List Op) where
  source : Source ops
  target : Target ops

def Jump.edge (jump : Jump ops) : Nat × Nat :=
  (jump.source.pc, jump.target.anchor + 1)

theorem target_has_delimiter (target : Target ops) :
    ops[target.anchor]? = some .else_ ∨ ops[target.anchor]? = some .end ∨
      ops[target.anchor]? = some .loop := by
  cases target with
  | elseBody mark => exact Or.inl mark.row
  | afterEnd mark => exact Or.inr (Or.inl mark.row)
  | loopBody mark => exact Or.inr (Or.inr mark.row)

private inductive Frame (ops : List Op) where
  | conditional (openIf : Mark ops .if_) (otherwise : Option (Mark ops .else_))
  | loop (openLoop : Mark ops .loop) (breaks : List (Source ops))

private def loopAt (frames : List (Frame ops)) (depth : Nat) :
    Option (Nat × Mark ops .loop × List (Source ops)) :=
  match frames with
  | [] => none
  | .conditional .. :: rest => shift (loopAt rest depth)
  | .loop opened breaks :: rest =>
      match depth with
      | 0 => some (0, opened, breaks)
      | next + 1 => shift (loopAt rest next)
where
  shift := Option.map (fun (index, opened, breaks) => (index + 1, opened, breaks))

/-- Follow the open-control stack in the interpreter's control_jumps.
    Breaks wait for their selected loop's closing delimiter. -/
private def scan (ops : List Op) (pc : Nat) (frames : List (Frame ops))
    (jumps : List (Jump ops)) : Nat → Option (List (Jump ops))
  | 0 => if frames.isEmpty then some jumps else none
  | fuel + 1 => do
      let (frames, jumps) ← match row : ops[pc]? with
        | some .if_ => some (.conditional ⟨pc, row⟩ none :: frames, jumps)
        | some .loop => some (.loop ⟨pc, row⟩ [] :: frames, jumps)
        | some .else_ =>
            match frames with
            | .conditional opened none :: rest =>
                some (.conditional opened (some ⟨pc, row⟩) :: rest, jumps)
            | _ => none
        | some .end =>
            let afterEnd := Target.afterEnd ⟨pc, row⟩
            match frames with
            | .loop opened breaks :: rest =>
                let exits := breaks.map (fun source => Jump.mk source afterEnd)
                some (rest, ⟨.backedge ⟨pc, row⟩, .loopBody opened⟩ :: (exits ++ jumps))
            | .conditional opened none :: rest =>
                some (rest, ⟨.if_ opened, afterEnd⟩ :: jumps)
            | .conditional opened (some otherwise) :: rest =>
                some (rest, ⟨.if_ opened, .elseBody otherwise⟩ :: ⟨.else_ otherwise, afterEnd⟩ :: jumps)
            | [] => none
        | some (.break depth) => do
            let (index, opened, breaks) ← loopAt frames depth
            some (frames.set index (.loop opened (.break ⟨pc, row⟩ :: breaks)), jumps)
        | some (.continue depth) => do
            let (_, opened, _) ← loopAt frames depth
            some (frames, ⟨.continue ⟨pc, row⟩, .loopBody opened⟩ :: jumps)
        | some .stop | some .plain => some (frames, jumps)
        | none => none
      scan ops (pc + 1) frames jumps fuel

def jumps (ops : List Op) : Option (List (Jump ops)) :=
  scan ops 0 [] [] ops.length

def edges (ops : List Op) : Option (List (Nat × Nat)) :=
  (StructuredControl.jumps ops).map (List.map Jump.edge)

theorem decoded_jump {ops : List Op} {jumps : List (Nat × Nat)} {source target : Nat}
    (decoded : edges ops = some jumps) (edge : (source, target) ∈ jumps) :
    ∃ jump : Jump ops, jump.edge = (source, target) := by
  unfold edges at decoded
  cases result : StructuredControl.jumps ops with
  | none => simp [result] at decoded
  | some found =>
    simp [result] at decoded
    rw [← decoded] at edge
    obtain ⟨jump, _, matched⟩ := List.mem_map.mp edge
    exact ⟨jump, matched⟩

end StructuredControl
