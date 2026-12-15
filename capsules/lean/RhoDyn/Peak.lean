import Std
namespace RhoDyn

/-- Starting with the first observation preserves signed peaks in an all-negative trace. -/
theorem fold_peak_le_iff (first bound : Int) (rest : List Int) :
    rest.foldl max first ≤ bound ↔ first ≤ bound ∧ ∀ x ∈ rest, x ≤ bound := by
  induction rest generalizing first with
  | nil => simp
  | cons x xs ih =>
    rw [List.foldl_cons, ih, Int.max_le]
    simp only [List.mem_cons, forall_eq_or_imp]
    exact and_assoc

/-- The peak is attained by an observation of the input trace. -/
theorem fold_peak_mem (first : Int) (rest : List Int) :
    rest.foldl max first ∈ first :: rest := by
  induction rest generalizing first with
  | nil => simp
  | cons x xs ih =>
    rw [List.foldl_cons]
    rcases List.mem_cons.mp (ih (max first x)) with chosen | tail
    · by_cases order : first ≤ x
      · rw [Int.max_eq_right order] at chosen
        simp [Int.max_eq_right order, chosen]
      · have reverse : x ≤ first := by omega
        rw [Int.max_eq_left reverse] at chosen
        simp [Int.max_eq_left reverse, chosen]
    · simp [tail]

/-- Positive affine re-expression commutes with the peak over a trace. -/
theorem affine_fold_peak (scale offset : Int) (positive : 0 < scale)
    (first : Int) (rest : List Int) :
    scale * (rest.foldl max first) + offset =
      (rest.map fun x => scale * x + offset).foldl max (scale * first + offset) := by
  have preserveMax (a b : Int) :
      scale * max a b + offset = max (scale * a + offset) (scale * b + offset) := by
    by_cases ordered : a ≤ b
    · have product := Int.mul_le_mul_of_nonneg_left ordered (Int.le_of_lt positive)
      rw [Int.max_eq_right ordered, Int.max_eq_right (by omega)]
    · have reverse : b ≤ a := by omega
      have product := Int.mul_le_mul_of_nonneg_left reverse (Int.le_of_lt positive)
      rw [Int.max_eq_left reverse, Int.max_eq_left (by omega)]
  induction rest generalizing first with
  | nil => rfl
  | cons x xs ih =>
    simp only [List.foldl_cons, List.map_cons]
    rw [ih, preserveMax]

#print axioms fold_peak_le_iff
#print axioms fold_peak_mem
#print axioms affine_fold_peak
end RhoDyn
