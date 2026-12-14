import Std
namespace RhoDyn

/-- Inclusive frame enumeration using signed integers before any float conversion. -/
def ctcGrid (start finish : Int) : List Int :=
  (List.range (finish + 1 - start).toNat).map (fun i : Nat => start + (i : Int))

theorem ctc_length (start finish : Int) :
    (ctcGrid start finish).length = (finish + 1 - start).toNat := by
  simp [ctcGrid]

theorem ctc_mem (start finish frame : Int) :
    frame ∈ ctcGrid start finish ↔ start ≤ frame ∧ frame ≤ finish := by
  simp only [ctcGrid, List.mem_map, List.mem_range]
  constructor
  · rintro ⟨i, hi, he⟩
    omega
  · intro h
    exact ⟨(frame - start).toNat, by omega, by omega⟩

theorem ctc_inj (start : Int) (i j : Nat)
    (h : start + (i : Int) = start + (j : Int)) : i = j := by
  omega

theorem ctc_nodup (start finish : Int) : (ctcGrid start finish).Nodup := by
  unfold ctcGrid List.Nodup
  rw [List.pairwise_map]
  exact List.Pairwise.imp (fun {i j} hij he => hij (ctc_inj start i j he)) List.nodup_range

/-- A frame's age is a valid numerator of normalized age on nonsingleton tracks. -/
theorem ctc_age_bounds (start finish frame : Int)
    (recorded : frame ∈ ctcGrid start finish) :
    0 ≤ frame - start ∧ frame - start ≤ finish - start := by
  obtain ⟨lo, hi⟩ := (ctc_mem start finish frame).mp recorded
  omega

#print axioms ctc_length
#print axioms ctc_mem
#print axioms ctc_nodup
#print axioms ctc_age_bounds
end RhoDyn
