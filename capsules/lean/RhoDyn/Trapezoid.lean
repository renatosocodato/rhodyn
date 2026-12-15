import RhoDyn.Rounding
namespace RhoDyn

/-- Each pair gives the interval duration and the sum of its endpoint
    signals. Dividing the weighted sum by two gives trapezoidal area. -/
def trapezoidTerms : List (Nat × Int) → List (Nat × Int)
  | (t, a) :: (u, b) :: xs => (u - t, a + b) :: trapezoidTerms ((u, b) :: xs)
  | _ => []

def trapezoidHeight (terms : List (Nat × Int)) : Int :=
  (terms.map Prod.snd).sum

def doubledTrapezoidArea (terms : List (Nat × Int)) : Int :=
  (terms.map fun (dt, height) => (dt : Int) * height).sum

def trapezoidDuration (terms : List (Nat × Int)) : Nat :=
  (terms.map Prod.fst).sum

theorem regular_trapezoid (terms : List (Nat × Int)) (step : Nat)
    (regular : ∀ term ∈ terms, term.1 = step) :
    doubledTrapezoidArea terms = (step : Int) * trapezoidHeight terms ∧
      trapezoidDuration terms = step * terms.length := by
  induction terms with
  | nil => simp [doubledTrapezoidArea, trapezoidHeight, trapezoidDuration]
  | cons term rest ih =>
    have ⟨weighted, elapsed⟩ := ih (fun x hx => regular x (by simp [hx]))
    have head := regular term (by simp)
    constructor
    · change (term.1 : Int) * term.2 + doubledTrapezoidArea rest =
        (step : Int) * (term.2 + trapezoidHeight rest)
      rw [head, weighted, Int.mul_add]
    · change term.1 + trapezoidDuration rest = step * (rest.length + 1)
      rw [head, elapsed, Nat.mul_add, Nat.mul_one, Nat.add_comm]

/-- At the same positive cadence and number of intervals, normalised
    trapezoid area ranks by the sum of adjacent endpoint heights. Both
    factors of two cancel when two normalised areas are compared. -/
theorem regular_normalised_area_order (a b : List (Nat × Int)) (step : Nat)
    (positive : 0 < step) (nonempty : 0 < a.length) (sameLength : a.length = b.length)
    (regularA : ∀ term ∈ a, term.1 = step) (regularB : ∀ term ∈ b, term.1 = step) :
    doubledTrapezoidArea a * (trapezoidDuration b : Int) ≤
      doubledTrapezoidArea b * (trapezoidDuration a : Int) ↔
      trapezoidHeight a ≤ trapezoidHeight b := by
  obtain ⟨aArea, aDuration⟩ := regular_trapezoid a step regularA
  obtain ⟨bArea, bDuration⟩ := regular_trapezoid b step regularB
  have stepPos : (0 : Int) < (step : Int) := by omega
  have durationPos : (0 : Int) < (step * a.length : Nat) := by
    exact Int.ofNat_lt.mpr (Nat.mul_pos positive nonempty)
  rw [aArea, bArea, aDuration, bDuration, ← sameLength]
  constructor
  · intro order
    have scaled : (step : Int) * trapezoidHeight a ≤ (step : Int) * trapezoidHeight b := by
      apply Int.le_of_mul_le_mul_left _ durationPos
      rw [Int.mul_comm _ ((step : Int) * trapezoidHeight a),
        Int.mul_comm _ ((step : Int) * trapezoidHeight b)]
      exact order
    exact Int.le_of_mul_le_mul_left scaled stepPos
  · intro order
    exact Int.mul_le_mul_of_nonneg_right (Int.mul_le_mul_of_nonneg_left order (Int.le_of_lt stepPos))
      (Int.le_of_lt durationPos)

#print axioms regular_trapezoid
#print axioms regular_normalised_area_order
end RhoDyn
