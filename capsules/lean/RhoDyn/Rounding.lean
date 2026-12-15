import Std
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

example : roundNonnegativeRatio 1 2 = 0 := by decide
example : roundNonnegativeRatio 3 2 = 2 := by decide
example : roundNonnegativeRatio 7 15 = 0 := by decide
example : roundNonnegativeRatio 8 15 = 1 := by decide
example : roundNonnegativeRatio 1000000000000000001 2000000000000000000 = 1 := by decide

#print axioms round_ratio_iff
#print axioms round_ratio_minimizes_error
#print axioms round_ratio_midpoint_even
end RhoDyn
