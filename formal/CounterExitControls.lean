import CounterNoop
import CounterTouch
import CounterControls

namespace Vva.CounterIR.Replay
open Sealed.Mutation.Counter

/-- A fully decoded no-op misses the required delta at its own return. -/
theorem noWriteRefused : ¬ ProviderLaw Noop.rows goodSites :=
  refusedProvider Noop.decoded (witnessRefuses (site := ⟨incrementSlot,2,"@9:5"⟩)
    (packValid (w := 255) (by decide)) (by decide +kernel))

/-- The staged certificate also forbids writing the same byte before the
    full-counter panic. Physical equality alone would allow this program. -/
theorem sameByteRefused : ¬ ProviderLaw Touch.rows partialSites :=
  refusedProvider Touch.decoded (witnessRefuses (site := ⟨incrementSlot,7,"@11:9"⟩)
    (packValid (w := 256) (by decide)) (by decide +kernel))

theorem sameByteState :
    run Touch.program 3 probeSlot [] {} = some ⟨.trapped (.explicit partialSites.full "counter full"),
      {receiver := some (pack 256), version := 1, lastWrite := some ⟨incrementSlot,7,"@11:9"⟩}, []⟩ := by
  decide +kernel

#print axioms noWriteRefused
#print axioms sameByteRefused
#print axioms sameByteState
end Vva.CounterIR.Replay
