import RhoDyn.ExactScaling
namespace RhoDyn

/-- Nearest integer to a nonnegative rational numerator/denominator.
    An exact midpoint goes to the even integer. -/
def roundNonnegativeRatio (numerator denominator : Nat) : Nat :=
  let q := numerator / denominator
  let r := numerator % denominator
  if denominator < 2 * r ∨ (denominator = 2 * r ∧ q % 2 = 1) then q + 1 else q

/-- The error multiplied by the denominator, avoiding any division. -/
def roundingError (numerator denominator key : Nat) : Nat :=
  (numerator - key * denominator) + (key * denominator - numerator)

theorem round_ratio_minimizes_error (n d key : Nat) (positive : 0 < d) :
    roundingError n d (roundNonnegativeRatio n d) ≤ roundingError n d key := by
  let q := n / d
  let r := n % d
  have decomposed : q * d + r = n := by
    simpa [q, r, Nat.mul_comm, Nat.add_comm] using Nat.mod_add_div n d
  have rem_lt : r < d := Nat.mod_lt n positive
  have upper_mul : (q + 1) * d = q * d + d := by simp [Nat.add_mul]
  have at_floor : roundingError n d q = r := by
    unfold roundingError
    omega
  have at_ceil : roundingError n d (q + 1) = d - r := by
    unfold roundingError
    omega
  have bound : r ≤ roundingError n d key ∨ d - r ≤ roundingError n d key := by
    by_cases lower : key ≤ q
    · left
      have mul := Nat.mul_le_mul_right d lower
      unfold roundingError
      omega
    · right
      have higher : q + 1 ≤ key := by omega
      have mul := Nat.mul_le_mul_right d higher
      unfold roundingError
      omega
  change roundingError n d (if d < 2 * r ∨ (d = 2 * r ∧ q % 2 = 1) then q + 1 else q) ≤ _
  split
  · rw [at_ceil]
    omega
  · rw [at_floor]
    omega

theorem round_ratio_midpoint_even (n d : Nat) (midpoint : d = 2 * (n % d)) :
    roundNonnegativeRatio n d % 2 = 0 := by
  simp only [roundNonnegativeRatio]
  split <;> omega

/-- At most half a step from the input, with even parity at either endpoint,
    uniquely characterizes the rounded key. -/
theorem round_ratio_iff (n d key : Nat) (positive : 0 < d) :
    roundNonnegativeRatio n d = key ↔
      2 * n ≤ 2 * (key * d) + d ∧ 2 * (key * d) ≤ 2 * n + d ∧
        ((2 * n = 2 * (key * d) + d ∨ 2 * (key * d) = 2 * n + d) → key % 2 = 0) := by
  let q := n / d
  let r := n % d
  have decomposed : q * d + r = n := by
    simpa [q, r, Nat.mul_comm, Nat.add_comm] using Nat.mod_add_div n d
  have rem_lt : r < d := Nat.mod_lt n positive
  have next_mul : (q + 1) * d = q * d + d := by simp [Nat.add_mul]
  have next_next_mul : (q + 2) * d = q * d + 2 * d := by simp [Nat.add_mul]
  change (if d < 2 * r ∨ (d = 2 * r ∧ q % 2 = 1) then q + 1 else q) = key ↔ _
  constructor
  · intro equality
    split at equality <;> subst key <;> omega
  · rintro ⟨leRight, leLeft, parity⟩
    have low : q ≤ key := by
      by_cases lower : q ≤ key
      · exact lower
      · have mul := Nat.mul_le_mul_right d (show key + 1 ≤ q by omega)
        rw [Nat.add_mul, Nat.one_mul] at mul
        omega
    have high : key ≤ q + 1 := by
      by_cases higher : key ≤ q + 1
      · exact higher
      · have mul := Nat.mul_le_mul_right d (show q + 2 ≤ key by omega)
        omega
    have neighbor : key = q ∨ key = q + 1 := by omega
    rcases neighbor with rfl | rfl <;> split <;> omega

/-- Changing the common positive integer scale of the numerator and
    denominator preserves the key, including at a midpoint. -/
theorem round_ratio_scale (n d scale : Nat) (positive : 0 < d) (scalePositive : 0 < scale) :
    roundNonnegativeRatio (scale * n) (scale * d) = roundNonnegativeRatio n d := by
  let key := roundNonnegativeRatio n d
  have ⟨leRight, leLeft, parity⟩ :=
    (round_ratio_iff n d key positive).mp rfl
  apply (round_ratio_iff _ _ key (Nat.mul_pos scalePositive positive)).mpr
  have center : 2 * (scale * n) = scale * (2 * n) := Nat.mul_left_comm _ _ _
  have product : 2 * (key * (scale * d)) = scale * (2 * (key * d)) := by
    rw [Nat.mul_left_comm key scale d, Nat.mul_left_comm 2 scale (key * d)]
  rw [center, product, ← Nat.mul_add, ← Nat.mul_add,
    Nat.mul_le_mul_left_iff scalePositive, Nat.mul_le_mul_left_iff scalePositive]
  refine ⟨leRight, leLeft, ?_⟩
  intro boundary
  exact parity (boundary.imp (Nat.eq_of_mul_eq_mul_left scalePositive)
    (Nat.eq_of_mul_eq_mul_left scalePositive))

/-- Derive the quantized residence fraction directly from the left-held
    intervals of a trace. The denominator is positive on a valid trace. -/
def residenceRankKey (digits : Nat) (low high : Int) (samples : List (Nat × Int)) : Nat :=
  let xs := intervals samples
  roundNonnegativeRatio (10 ^ digits * residence (inWindow low high) xs) (totalTime xs)

/-- The integer ranking key of each trace survives exact positive changes
    of scale, with the window transformed along with the signal. -/
theorem affine_residence_rank_key (digits k b : Nat) (a c low high : Int)
    (timePositive : 0 < k) (signalPositive : 0 < a) (samples : List (Nat × Int))
    (durationPositive : 0 < totalTime (intervals samples)) :
    residenceRankKey digits (a * low + c) (a * high + c) (samples.map (affineSample k b a c)) =
      residenceRankKey digits low high samples := by
  obtain ⟨r, t⟩ := affine_trace_times k b a c low high signalPositive samples
  simp only [residenceRankKey]
  rw [r, t, Nat.mul_left_comm (10 ^ digits) k]
  exact round_ratio_scale _ _ _ durationPositive timePositive

/-- Exact coordinatewise agreement after cross-scaling implies identical
    residence keys on the two original lattices. Times start at a common
    relative origin, and the signal windows must agree after rescaling. -/
theorem matched_lattice_residence_key (digits leftTime rightTime : Nat)
    (leftSignal rightSignal leftLow leftHigh rightLow rightHigh : Int)
    (left right : List (Nat × Int))
    (leftTimePos : 0 < leftTime) (rightTimePos : 0 < rightTime)
    (leftSignalPos : 0 < leftSignal) (rightSignalPos : 0 < rightSignal)
    (leftDuration : 0 < totalTime (intervals left))
    (rightDuration : 0 < totalTime (intervals right))
    (samplesMatch : left.map (affineSample leftTime 0 leftSignal 0) =
      right.map (affineSample rightTime 0 rightSignal 0))
    (lowMatch : leftSignal * leftLow = rightSignal * rightLow)
    (highMatch : leftSignal * leftHigh = rightSignal * rightHigh) :
    residenceRankKey digits leftLow leftHigh left = residenceRankKey digits rightLow rightHigh right := by
  have lhs := affine_residence_rank_key digits leftTime 0 leftSignal 0 leftLow leftHigh
    leftTimePos leftSignalPos left leftDuration
  have rhs := affine_residence_rank_key digits rightTime 0 rightSignal 0 rightLow rightHigh
    rightTimePos rightSignalPos right rightDuration
  simp only [Int.add_zero] at lhs rhs
  rw [samplesMatch, lowMatch, highMatch, rhs] at lhs
  exact lhs.symm

example : roundNonnegativeRatio 1 2 = 0 := by decide
example : roundNonnegativeRatio 3 2 = 2 := by decide
example : roundNonnegativeRatio 7 15 = 0 := by decide
example : roundNonnegativeRatio 8 15 = 1 := by decide
example : roundNonnegativeRatio 1000000000000000001 2000000000000000000 = 1 := by decide

#print axioms round_ratio_iff
#print axioms round_ratio_scale
#print axioms affine_residence_rank_key
#print axioms matched_lattice_residence_key
#print axioms round_ratio_minimizes_error
#print axioms round_ratio_midpoint_even
end RhoDyn
