import HttpNameStep

namespace Vva.HttpRejection.OwnedText

/-- One finite traversal from the head of to_vec (PC 5). A successful push
    appends the indexed byte at PC 18. The checked addition at PC 23 is
    the machine addition on the index. PC 36 moves the finished vector. -/
inductive CopyRun (view : Bytes) : Nat → Bytes → Bytes → Prop where
  | done {i acc} (outside : view.length ≤ i) : CopyRun view i acc acc
  | step {i acc byte result}
      (inside : i < view.length) (atByte : view[i]? = some byte)
      (add : (BitVec.ofNat 64 i + 1#64).toNat = i + 1)
      (rest : CopyRun view (i+1) (acc ++ [byte]) result) : CopyRun view i acc result

theorem copy_prefix (view : Bytes) (word : view.length < 2^64) (i : Nat)
    (bounded : i ≤ view.length) : CopyRun view i (view.take i) view := by
  by_cases inside : i < view.length
  · have next := copy_prefix view word (i+1) (by omega)
    have atByte : view[i]? = some view[i] := List.getElem?_eq_getElem inside
    rw [List.take_succ_eq_append_getElem inside] at next
    refine .step inside atByte ?_ next
    change (BitVec.ofNat 64 i + BitVec.ofNat 64 1).toNat = _
    rw [BitVec.ofNat_add_ofNat, BitVec.toNat_ofNat, Nat.mod_eq_of_lt]
    omega
  · have eq : i = view.length := by omega
    subst i
    rw [List.take_length]
    exact .done (by omega)
termination_by view.length - i

theorem copy_exact (view : Bytes) (word : view.length < 2^64) : CopyRun view 0 [] view :=
  by simpa using copy_prefix view word 0 (Nat.zero_le _)

#print axioms copy_exact

end Vva.HttpRejection.OwnedText
