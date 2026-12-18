import CounterGood
import CounterLost
import CounterPartial
import CounterFull
import CounterRange
import CounterQuarter0
import CounterQuarter1
import CounterQuarter2
import CounterQuarter3

namespace Vva.CounterIR.Replay
open Calls Sealed.Mutation.Counter
set_option maxRecDepth 32768

def goodSites : Sites := ⟨⟨incrementSlot,22,"@12:5"⟩,⟨incrementSlot,6,"@10:28"⟩⟩
def lostSites : Sites := ⟨⟨incrementSlot,27,"@13:5"⟩,⟨incrementSlot,6,"@10:28"⟩⟩
def partialSites : Sites := ⟨⟨incrementSlot,26,"@15:5"⟩,⟨incrementSlot,10,"@12:9"⟩⟩

theorem admitted : Admitted Good.program goodSites :=
  ⟨⟨⟨q0,q1⟩,⟨q2,q3⟩⟩, by decide +kernel,
    fun w h => ⟨⟨makeSlot,17,"@4:41"⟩,CounterRange.outside w h⟩⟩

theorem goodProvider : ProviderLaw Good.rows goodSites := ⟨_,Good.decoded,admitted⟩

theorem goodEvidence : Sealed.Mutation.Evidence (owner Good.program) (contract api) :=
  ownerEvidence admitted

theorem lostState :
    method Lost.program (pack 255) = some ⟨.returned .unit,
      {receiver := some overflowPost, lastWrite := some ⟨incrementSlot,27,"@13:5"⟩}, []⟩ ∧
    reader Lost.program overflowPost = some ⟨.returned (.word 0), {receiver := some overflowPost}, []⟩ ∧
    advance 255 = some overflowPost.cache := by decide +kernel

theorem partialState :
    method Partial.program (pack 256) = some ⟨.trapped (.explicit ⟨incrementSlot,10,"@12:9"⟩ "counter full"),
      {receiver := some partialPost, lastWrite := some ⟨incrementSlot,7,"@11:9"⟩}, []⟩ ∧
    partialPost.valid ∧ partialPost.cache = (pack 256).cache ∧ partialPost ≠ pack 256 := by
  exact ⟨by decide +kernel,partialWitness.2⟩

theorem lostRefused : ¬ ProviderLaw Lost.rows lostSites :=
  refusedProvider Lost.decoded (witnessRefuses (site := ⟨incrementSlot,27,"@13:5"⟩) (packValid (w := 255) (by decide))
    (by decide +kernel))

theorem partialRefused : ¬ ProviderLaw Partial.rows partialSites :=
  refusedProvider Partial.decoded (witnessRefuses (site := ⟨incrementSlot,7,"@11:9"⟩) (packValid (w := 256) (by decide))
    (by decide +kernel))

/-- No replacement pair of site labels can rescue either bad method. -/
theorem lostAnySites (c : Sites) : ¬ ProviderLaw Lost.rows c := by
  apply refusedProvider Lost.decoded
  intro h
  have eq := (binding h (pack 255) (packValid (by decide))).1
  rw [lostState.1] at eq
  have hr := congrArg (fun r : Result => r.heap.receiver) (Option.some.inj eq)
  exact (by decide : some overflowPost ≠ some (pack 256)) hr

theorem partialAnySites (c : Sites) : ¬ ProviderLaw Partial.rows c := by
  apply refusedProvider Partial.decoded
  intro h
  have eq := (binding h (pack 256) (packValid (by decide))).1
  rw [partialState.1] at eq
  have hr := congrArg (fun r : Result => r.heap.receiver) (Option.some.inj eq)
  exact partialWitness.2.2.2 (Option.some.inj hr)

/-- The next row shares the emitted source token in each pair. -/
theorem wrongTrapRow : ¬ ProviderLaw Good.rows {goodSites with full := ⟨incrementSlot,7,"@10:28"⟩} :=
  refusedProvider Good.decoded (witnessRefuses (site := goodSites.full) (packValid (w := 256) (by decide))
    (by decide +kernel))

theorem wrongPublishRow : ¬ ProviderLaw Good.rows {goodSites with publish := ⟨incrementSlot,23,"@12:5"⟩} :=
  refusedProvider Good.decoded (witnessRefuses (site := goodSites.publish) (packValid (w := 255) (by decide))
    (by decide +kernel))

def fresh : Claim := ⟨⟨probeSlot,12,"@23:5"⟩,⟨probeSlot,10,"@23:5"⟩,false⟩
def stale : Claim := ⟨⟨probeSlot,12,"@23:5"⟩,⟨probeSlot,4,"@21:15"⟩,true⟩

/-- The old operand still has its read provenance after the copy. The
    exclusive call advanced the receiver epoch, and the reread used the new one. -/
theorem observedOperands : (run Good.program 3 probeSlot [] {}).map Result.uses =
    some [⟨⟨probeSlot,12,"@23:5"⟩,2,some ⟨2,⟨probeSlot,10,"@23:5"⟩⟩,some ⟨1,⟨probeSlot,4,"@21:15"⟩⟩⟩] := by
  decide +kernel

theorem freshClient : ClientLaw Good.rows goodSites fresh :=
  ⟨_,Good.decoded,admitted,by decide +kernel⟩

theorem staleClient : ¬ ClientLaw Good.rows goodSites stale :=
  refusedClient Good.decoded (by decide +kernel)

private def returnedWord (p : Program) : Option Control :=
  (run p 3 probeSlot [] {}).map Result.control

theorem probeResults :
    returnedWord Good.program = some (.returned (.word 1)) ∧
    returnedWord Lost.program = some (.returned (.word (-255))) ∧
    run Full.program 3 probeSlot [] {} = some ⟨.trapped (.explicit goodSites.full "counter full"),
      {receiver := some (pack 256), version := 1}, []⟩ ∧
    run Partial.program 3 probeSlot [] {} = some ⟨.trapped (.explicit partialSites.full "counter full"),
      {receiver := some partialPost, version := 1, lastWrite := some ⟨incrementSlot,7,"@11:9"⟩}, []⟩ := by
  decide +kernel

#print axioms goodProvider
#print axioms goodEvidence
#print axioms lostState
#print axioms partialState
#print axioms lostRefused
#print axioms partialRefused
#print axioms lostAnySites
#print axioms partialAnySites
#print axioms wrongTrapRow
#print axioms wrongPublishRow
#print axioms observedOperands
#print axioms freshClient
#print axioms staleClient
#print axioms probeResults
end Vva.CounterIR.Replay
