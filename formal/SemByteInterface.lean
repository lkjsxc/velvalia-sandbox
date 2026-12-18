import SemByteControls

/-! Independent type ascription of the 32 audited SemByte results. Each
expected type is written out here (the universal theorems follow the §6.5/§6.6
interfaces verbatim), so a same-named declaration of a weaker type, such as
`True`, fails to elaborate even if its axiom report is clean.

Exact declaration identity: the ascriptions sit in the root namespace with no
`open`, every audited result is referenced by its full name behind the
`_root_` prefix (resolved exactly, never through a nearer namespace) and every
vocabulary constant is fully qualified. `check-sem-byte.sh` requires these
root references to be exactly the literal inventory and runs a shadow-name control: a correctly typed
nearer `Vva.SemByte.Interface.selected_refinement` cannot stand in for a
weakened audited constant. The proof-source policy refuses `export` aliases. -/
example : ∀ (x y : Vva.SemByte.Word),
    Vva.LowerArith.nativeChecked true .add x y = Vva.IRStep.checkedWord .i64 .add x y :=
  @_root_.Vva.SemByte.checked_add_i64

example : ∀ (x y : Vva.SemByte.Word),
    (Vva.LowerArith.add64 x y).flags.overflow = true ↔ Vva.IRStep.checkedWord .i64 .add x y = none :=
  @_root_.Vva.SemByte.overflow_iff

example : ∀ (mem : Vva.SemByte.Memory) (a : Nat) (w : Vva.SemByte.Word), Vva.SemByte.load64 (Vva.SemByte.store64 mem a w) a = w :=
  @_root_.Vva.SemByte.store_load_same

example : ∀ (mem : Vva.SemByte.Memory) (a b : Nat) (w : Vva.SemByte.Word), (a + 8 ≤ b ∨ b + 8 ≤ a) →
    Vva.SemByte.load64 (Vva.SemByte.store64 mem a w) b = Vva.SemByte.load64 mem b :=
  @_root_.Vva.SemByte.store_load_other

example : ∀ (frame : Vva.SemByte.Frame) {a b : Nat}, frame.extent ≤ frame.base →
    Vva.SemByte.SlotOK frame.extent a → Vva.SemByte.SlotOK frame.extent b → a ≠ b →
    ∀ j, Vva.SemByte.InSlot frame a j → ¬ Vva.SemByte.InSlot frame b j :=
  @_root_.Vva.SemByte.frame_cells_disjoint

example : ∀ (rho : Vva.SemByte.Inputs) (symbols : Vva.SemByte.Symbols) (action : Vva.SemByte.Action),
    Vva.SemByte.evalSymbols rho (Vva.SemByte.track symbols action) = Vva.SemByte.applyAction (Vva.SemByte.evalSymbols rho symbols) action :=
  @_root_.Vva.SemByte.track_sound

example : ∀ (f : Vva.SemByte.Function), Vva.SemByte.Supported f → ∀ (rho : Vva.SemByte.Inputs),
    ∃ leaf, leaf ∈ Vva.SemByte.terminalPaths f ∧ Vva.SemByte.PathHolds rho leaf.guards ∧
      ∀ other, other ∈ Vva.SemByte.terminalPaths f → Vva.SemByte.PathHolds rho other.guards → other = leaf :=
  @_root_.Vva.SemByte.ir_paths_cover

example : ∀ (f : Vva.SemByte.Function), Vva.SemByte.Supported f → ∀ (rho : Vva.SemByte.Inputs) (q : Vva.SemByte.GuardedCut),
    q ∈ Vva.SemByte.sourceCuts f → Vva.SemByte.PathHolds rho q.guards → Vva.SemByte.IRReachCut f (Vva.SemByte.argumentsFromInputs f rho) rho q :=
  @_root_.Vva.SemByte.ir_path_sound

example : ∀ (f : Vva.SemByte.Function), Vva.SemByte.Supported f → ∀ (args : Fin f.params → Vva.SemByte.Word) (left right : Vva.SemByte.SourceExit),
    Vva.SemByte.IRExecution f args left → Vva.SemByte.IRExecution f args right → left = right :=
  @_root_.Vva.SemByte.ir_outcome_unique

example : ∀ (image : Vva.SemByte.Image) (code : Vva.SemByte.Code), Vva.SemByte.decode image = some code →
    Vva.SemByte.Encodes image code ∧ Vva.SemByte.CodeWellFormed image code :=
  @_root_.Vva.SemByte.decode_sound

example : ∀ (image : Vva.SemByte.Image) (code : Vva.SemByte.Code) (g : Vva.SemByte.GuardRegion), Vva.SemByte.decode image = some code →
    Vva.SemByte.checkGuard image code g = true → Vva.SemByte.GuardShape image code g :=
  @_root_.Vva.SemByte.guard_shape

example : ∀ (image : Vva.SemByte.Image) (code : Vva.SemByte.Code) (g : Vva.SemByte.GuardRegion), Vva.SemByte.decode image = some code →
    Vva.SemByte.checkGuard image code g = true → ∀ (initial : Vva.SemByte.Machine) (x y result : Vva.SemByte.Word),
    Vva.SemByte.GuardEntry g initial x y → Vva.IRStep.checkedWord .i64 .add x y = some result →
    ∃ final, Vva.LowerMachine.Trace (Vva.SemByte.step image code) initial final ∧
      Vva.SemByte.NormalGuardExit g initial final result :=
  @_root_.Vva.SemByte.guard_normal

example : ∀ (image : Vva.SemByte.Image) (code : Vva.SemByte.Code) (g : Vva.SemByte.GuardRegion), Vva.SemByte.decode image = some code →
    Vva.SemByte.checkGuard image code g = true → ∀ (initial : Vva.SemByte.Machine) (x y : Vva.SemByte.Word),
    Vva.SemByte.GuardEntry g initial x y → Vva.IRStep.checkedWord .i64 .add x y = none →
    ∃ final, Vva.LowerMachine.Trace (Vva.SemByte.step image code) initial final ∧
      Vva.SemByte.TrapGuardExit image g initial final :=
  @_root_.Vva.SemByte.guard_trap

example : ∀ (image : Vva.SemByte.Image) (code : Vva.SemByte.Code) (frame : Vva.SemByte.Frame), Vva.SemByte.decode image = some code →
    Vva.SemByte.bodyWritesAllowed image code = true → ∀ (initial final : Vva.SemByte.Machine),
    Vva.SemByte.FrameEntry frame image initial → Vva.SemByte.BodyTrace image code initial final →
    Vva.SemByte.BodyFrame frame initial final :=
  @_root_.Vva.SemByte.frame_preserved

example : ∀ (image : Vva.SemByte.Image) (code : Vva.SemByte.Code) (frame : Vva.SemByte.Frame), Vva.SemByte.decode image = some code →
    Vva.SemByte.exactEpilogue image code = true → ∀ (initial : Vva.SemByte.Machine), Vva.SemByte.EpilogueEntry frame image initial →
    ∃ final, Vva.LowerMachine.Trace (Vva.SemByte.step image code) initial final ∧
      Vva.SemByte.EpilogueEffect frame initial final :=
  @_root_.Vva.SemByte.epilogue_return

example : ∀ (rows : List String) (functionId : Nat) (image : Vva.SemByte.Image) (plan : Vva.SemByte.Plan),
    Vva.SemByte.validateIR rows functionId image plan = true →
    ∃ f code,
      Vva.SemByte.decodeFunction rows functionId = some f ∧
      Vva.SemByte.decode image = some code ∧
      ∀ (args : Fin f.params → Vva.SemByte.Word) (frame : Vva.SemByte.Frame) (initial : Vva.SemByte.Machine),
        Vva.SemByte.Entry frame image f args initial →
        ∀ q ∈ Vva.SemByte.sourceCuts f,
          Vva.SemByte.PathHolds (Vva.SemByte.snapshot frame initial) q.guards →
          ∃ c final,
            Vva.SemByte.cutFor plan q = some c ∧
            Vva.SemByte.IRReachCut f args (Vva.SemByte.snapshot frame initial) q ∧
            Vva.LowerMachine.Trace (Vva.SemByte.step image code) initial final ∧
            Vva.SemByte.AtCut c final ∧
            Vva.SemByte.CutStorage f (Vva.SemByte.snapshot frame initial) q c final :=
  @_root_.Vva.SemByte.every_cutpoint

example : ∀ (rows : List String) (functionId : Nat) (image : Vva.SemByte.Image) (plan : Vva.SemByte.Plan),
    Vva.SemByte.validateIR rows functionId image plan = true →
    ∃ f code,
      Vva.SemByte.decodeFunction rows functionId = some f ∧
      Vva.SemByte.decode image = some code ∧
      ∀ (args : Fin f.params → Vva.SemByte.Word) (frame : Vva.SemByte.Frame)
        (initial observed : Vva.SemByte.Machine),
        Vva.SemByte.Entry frame image f args initial →
        ∀ q ∈ Vva.SemByte.sourceCuts f, ∀ c,
          Vva.SemByte.cutFor plan q = some c →
          Vva.SemByte.PathHolds (Vva.SemByte.snapshot frame initial) q.guards →
          Vva.LowerMachine.Trace (Vva.SemByte.step image code) initial observed →
          Vva.SemByte.AtCut c observed →
          Vva.SemByte.CutStorage f (Vva.SemByte.snapshot frame initial) q c observed :=
  @_root_.Vva.SemByte.every_execution_at_cut

example : ∀ (rows : List String) (functionId : Nat) (image : Vva.SemByte.Image) (plan : Vva.SemByte.Plan)
    (f : Vva.SemByte.Function) (code : Vva.SemByte.Code),
    Vva.SemByte.decodeFunction rows functionId = some f →
    Vva.SemByte.decode image = some code →
    Vva.SemByte.validateIR rows functionId image plan = true →
    ∀ (args : Fin f.params → Vva.SemByte.Word) (frame : Vva.SemByte.Frame) (initial : Vva.SemByte.Machine) (value : Vva.SemByte.Word),
    Vva.SemByte.Entry frame image f args initial →
    Vva.SemByte.IRExecution f args (.returned value) →
    ∃ final,
      Vva.LowerMachine.Trace (Vva.SemByte.step image code) initial final ∧
      Vva.SemByte.NormalABI frame initial final value :=
  @_root_.Vva.SemByte.normal_return

example : ∀ (rows : List String) (functionId : Nat) (image : Vva.SemByte.Image) (plan : Vva.SemByte.Plan)
    (f : Vva.SemByte.Function) (code : Vva.SemByte.Code),
    Vva.SemByte.decodeFunction rows functionId = some f →
    Vva.SemByte.decode image = some code →
    Vva.SemByte.validateIR rows functionId image plan = true →
    ∀ (args : Fin f.params → Vva.SemByte.Word) (frame : Vva.SemByte.Frame) (initial : Vva.SemByte.Machine) (site : Vva.SemByte.Site),
    Vva.SemByte.Entry frame image f args initial →
    Vva.SemByte.IRExecution f args (.overflow site) →
    ∃ final,
      Vva.LowerMachine.Trace (Vva.SemByte.step image code) initial final ∧
      Vva.SemByte.TrapABI frame image site initial final :=
  @_root_.Vva.SemByte.overflow_handoff

example : ∀ (rows : List String) (functionId : Nat) (image : Vva.SemByte.Image) (plan : Vva.SemByte.Plan),
    Vva.SemByte.validateIR rows functionId image plan = true →
    ∃ f code,
      Vva.SemByte.decodeFunction rows functionId = some f ∧
      Vva.SemByte.decode image = some code ∧
      ∀ (args : Fin f.params → Vva.SemByte.Word) (frame : Vva.SemByte.Frame) (initial : Vva.SemByte.Machine),
        Vva.SemByte.Entry frame image f args initial →
        ∃ final,
          Vva.LowerMachine.Trace (Vva.SemByte.step image code) initial final ∧
          Vva.SemByte.Terminal final ∧
          Vva.SemByte.RefinesTerminal frame image f args initial final :=
  @_root_.Vva.SemByte.selected_refinement

example : ∀ (rows : List String) (functionId : Nat) (image : Vva.SemByte.Image) (plan : Vva.SemByte.Plan),
    Vva.SemByte.validateIR rows functionId image plan = true →
    ∃ f code,
      Vva.SemByte.decodeFunction rows functionId = some f ∧
      Vva.SemByte.decode image = some code ∧
      ∀ (args : Fin f.params → Vva.SemByte.Word) (frame : Vva.SemByte.Frame)
        (initial observed : Vva.SemByte.Machine),
        Vva.SemByte.Entry frame image f args initial →
        Vva.LowerMachine.Trace (Vva.SemByte.step image code) initial observed →
        Vva.SemByte.Terminal observed →
        Vva.SemByte.RefinesTerminal frame image f args initial observed :=
  @_root_.Vva.SemByte.every_terminal_execution

example : ∀ (rows : List String) (functionId : Nat) (image : Vva.SemByte.Image)
    (f : Vva.SemByte.Function) (code : Vva.SemByte.Code),
    Vva.SemByte.decodeFunction rows functionId = some f →
    Vva.SemByte.decode image = some code →
    ∀ (args : Fin f.params → Vva.SemByte.Word) (frame : Vva.SemByte.Frame)
      (initial observed : Vva.SemByte.Machine) (expected : Vva.SemByte.SourceExit),
    Vva.SemByte.Entry frame image f args initial →
    Vva.SemByte.IRExecution f args expected →
    Vva.LowerMachine.Trace (Vva.SemByte.step image code) initial observed →
    Vva.SemByte.Terminal observed →
    ¬ Vva.SemByte.ExitMatch frame image expected initial observed →
    ∀ plan, Vva.SemByte.validateIR rows functionId image plan = false :=
  @_root_.Vva.SemByte.counterexample_refuses

example : ∀ (expected : Vva.SemByte.Selection) (quoted : Vva.SemByte.QuotedArtifacts)
    (packet : List Vva.SemByte.Byte) (binding : Vva.SemByte.Binding),
    Vva.SemByte.bindPacket expected quoted packet = some binding →
    Vva.SemByte.BoundData expected quoted binding :=
  @_root_.Vva.SemByte.bind_packet_sound

example : ∀ (expected : Vva.SemByte.Selection) (quoted : Vva.SemByte.QuotedArtifacts)
    (packet : List Vva.SemByte.Byte) (binding : Vva.SemByte.Binding),
    Vva.SemByte.bindPacket expected quoted packet = some binding →
    Vva.SemByte.validateIR binding.rows binding.functionId binding.image binding.plan = true →
    Vva.Evidence.ProofEvidence (Vva.SemByte.semByteObligation expected quoted binding) :=
  @_root_.Vva.SemByte.bound_refinement

/-- The typed obligation's claim is the selected universal statement, not
merely `Vva.SemByte.validateIR = true`. -/
example (expected : Vva.SemByte.Selection) (quoted : Vva.SemByte.QuotedArtifacts) (binding : Vva.SemByte.Binding) :
    Vva.Evidence.Claim (Vva.SemByte.semByteObligation expected quoted binding) =
      (Vva.SemByte.BoundData expected quoted binding ∧
        Vva.SemByte.SemByteStatement binding.rows binding.functionId binding.image binding.plan) := rfl

example : Vva.SemByte.PositiveControls := @_root_.Vva.SemByte.positive_controls
example : Vva.SemByte.ArithmeticMutantControls := @_root_.Vva.SemByte.arithmetic_mutant_controls
example : Vva.SemByte.StorageMutantControls := @_root_.Vva.SemByte.storage_mutant_controls
example : Vva.SemByte.AbiMutantControls := @_root_.Vva.SemByte.abi_mutant_controls
example : Vva.SemByte.BindingMutantControls := @_root_.Vva.SemByte.binding_mutant_controls
example : Vva.SemByte.DecoderMutantControls := @_root_.Vva.SemByte.decoder_mutant_controls
example : Vva.SemByte.ScopeRefusalControls := @_root_.Vva.SemByte.scope_refusal_controls
example : Vva.SemByte.AdmissionNotEquivalence := @_root_.Vva.SemByte.admission_not_equivalence

