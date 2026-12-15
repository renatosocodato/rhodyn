import Std
namespace RhoDyn

/-- The lower and upper order statistics bracket a type-7 quartile.
    Store the numerator over four to preserve the strict comparison. -/
def quartileNumerator (remainder : Nat) (lower upper : Int) : Int :=
  (4 - (remainder : Int)) * lower + (remainder : Int) * upper

/-- For a sampled value outside the open gap between neighbouring order
    statistics, an inclusive comparison with a fractional interpolant
    agrees with the upper order-statistic comparison. -/
theorem quartile_class_of_neighbours {remainder : Nat} {lower upper value : Int}
    (fractional : remainder ∈ [1, 2, 3]) (ordered : lower ≤ upper)
    (outsideGap : value ≤ lower ∨ upper ≤ value) :
    quartileNumerator remainder lower upper ≤ 4 * value ↔ upper ≤ value := by
  simp at fractional
  rcases fractional with rfl | rfl | rfl <;>
    simp [quartileNumerator] <;> omega

#print axioms quartile_class_of_neighbours
end RhoDyn
