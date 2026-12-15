import Std
namespace RhoDyn

structure ExactResidualRow where
  observed : Int
  fitted : Int
  weight : Nat

def residualTerm (row : ExactResidualRow) : Nat :=
  row.weight * (row.observed - row.fitted).natAbs ^ 2

def exactWeightedRSS (rows : List ExactResidualRow) : Nat :=
  (rows.map residualTerm).sum

theorem residual_term_zero (row : ExactResidualRow) :
    residualTerm row = 0 ↔ row.weight = 0 ∨ row.observed = row.fitted := by
  simp [residualTerm, Nat.mul_eq_zero, Nat.pow_succ, Int.sub_eq_zero]

/-- A zero weighted loss requires exact fit at every positive-weight row.
    Zero-weight rows make no contribution. -/
theorem weighted_rss_zero (rows : List ExactResidualRow) :
    exactWeightedRSS rows = 0 ↔
      ∀ row ∈ rows, row.weight = 0 ∨ row.observed = row.fitted := by
  induction rows with
  | nil => simp [exactWeightedRSS]
  | cons row rest ih =>
    simp only [exactWeightedRSS, List.map_cons, List.sum_cons] at ih ⊢
    rw [Nat.add_eq_zero_iff, residual_term_zero, ih]
    simp

def affineResidualRow (gain offset : Int) (row : ExactResidualRow) : ExactResidualRow :=
  ⟨gain * row.observed + offset, gain * row.fitted + offset, row.weight⟩

theorem weighted_rss_affine (rows : List ExactResidualRow) (gain offset : Int) :
    exactWeightedRSS (rows.map (affineResidualRow gain offset)) =
      gain.natAbs ^ 2 * exactWeightedRSS rows := by
  induction rows with
  | nil => simp [exactWeightedRSS]
  | cons row rest ih =>
    simp only [exactWeightedRSS, List.map_cons, List.sum_cons] at ih ⊢
    rw [ih, Nat.mul_add]
    congr 1
    unfold residualTerm affineResidualRow
    have change :
        gain * row.observed + offset - (gain * row.fitted + offset) =
          gain * (row.observed - row.fitted) := by
      rw [Int.mul_sub]
      omega
    change row.weight *
        (gain * row.observed + offset - (gain * row.fitted + offset)).natAbs ^ 2 =
      gain.natAbs ^ 2 * (row.weight * (row.observed - row.fitted).natAbs ^ 2)
    rw [change, Int.natAbs_mul, Nat.mul_pow]
    ac_rfl

/-- Within a fixed observation count and parameter penalty, the score is a
    nondecreasing transform of residual loss after the floor. The raw-loss
    tie-break recovers the same ranking even below the floor. -/
theorem fixed_design_fit_order (score : Nat → Int) (floor left right : Nat)
    (ordered : ∀ a b, a ≤ b → score a ≤ score b) :
    (score (max floor left) < score (max floor right) ∨
      (score (max floor left) = score (max floor right) ∧ left ≤ right)) ↔ left ≤ right := by
  constructor
  · intro ranks
    rcases ranks with strict | ⟨_, loss⟩
    · by_cases order : left ≤ right
      · exact order
      · have floorOrder : max floor right ≤ max floor left :=
          Nat.max_le.mpr ⟨Nat.le_max_left floor left,
            Nat.le_trans (by omega : right ≤ left) (Nat.le_max_right floor left)⟩
        have contrary := ordered _ _ floorOrder
        omega
    · exact loss
  · intro loss
    have floorOrder : max floor left ≤ max floor right :=
      Nat.max_le.mpr ⟨Nat.le_max_left floor right, Nat.le_trans loss (Nat.le_max_right floor right)⟩
    have scoreOrder := ordered _ _ floorOrder
    omega

/-- The strict comparison used by sorting yields the same order. -/
theorem fixed_design_fit_strict_order (score : Nat → Int) (floor left right : Nat)
    (ordered : ∀ a b, a ≤ b → score a ≤ score b) :
    (score (max floor left) < score (max floor right) ∨
      (score (max floor left) = score (max floor right) ∧ left < right)) ↔ left < right := by
  have reverseOrder := fixed_design_fit_order score floor right left ordered
  omega

#print axioms weighted_rss_zero
#print axioms weighted_rss_affine
#print axioms fixed_design_fit_order
#print axioms fixed_design_fit_strict_order
end RhoDyn
