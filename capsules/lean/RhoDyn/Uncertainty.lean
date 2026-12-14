import Std
namespace RhoDyn

/-- Each draw contributes every observation in the selected group. -/
def groupedResample (groups : Fin g → List α) (draws : List (Fin g)) : List α :=
  draws.flatMap groups

theorem grouped_length (groups : Fin g → List α) (draws : List (Fin g)) :
    (groupedResample groups draws).length = (draws.map fun i => (groups i).length).sum := by
  induction draws with
  | nil => rfl
  | cons i rest ih => simp [groupedResample] at ih ⊢

theorem grouped_length_lower (groups : Fin g → List α) (draws : List (Fin g))
    (nonempty : ∀ i, 0 < (groups i).length) :
    draws.length ≤ (groupedResample groups draws).length := by
  induction draws with
  | nil => simp [groupedResample]
  | cons i rest ih =>
    have positive := nonempty i
    simp [groupedResample] at ih ⊢
    omega

/-- Splitting a rearrangement preserves the two arm sizes and pooled multiset. -/
theorem permutation_split (a b shuffled : List α)
    (permuted : shuffled.Perm (a ++ b)) :
    (shuffled.take a.length).length = a.length ∧
    (shuffled.drop a.length).length = b.length ∧
    ((shuffled.take a.length) ++ (shuffled.drop a.length)).Perm (a ++ b) := by
  have lengthEq := permuted.length_eq
  simp only [List.length_append] at lengthEq
  refine ⟨?_, ?_, ?_⟩
  · rw [List.length_take]
    omega
  · rw [List.length_drop]
    omega
  · simpa only [List.take_append_drop] using permuted

/-- Numerator and denominator of the add-one simulated tail estimate.
The denominator stays positive even when evaluating the empty list algebraically. -/
def tailCounts (extreme : α → Bool) (draws : List α) : Nat × Nat :=
  ((draws.filter extreme).length + 1, draws.length + 1)

theorem tail_counts_bounded (extreme : α → Bool) (draws : List α) :
    1 ≤ (tailCounts extreme draws).1 ∧
      (tailCounts extreme draws).1 ≤ (tailCounts extreme draws).2 := by
  have h := List.length_filter_le extreme draws
  simp [tailCounts]
  omega

theorem interval_inside_iff (lo hi margin : Int) (ordered : lo ≤ hi) :
    (-margin ≤ lo ∧ hi ≤ margin) ↔
      ∀ x, lo ≤ x → x ≤ hi → -margin ≤ x ∧ x ≤ margin := by
  constructor
  · intro h x hlo hhi
    omega
  · intro h
    exact ⟨(h lo (Int.le_refl _) ordered).1, (h hi ordered (Int.le_refl _)).2⟩

theorem tail_counts_mono (p q : α → Bool) (draws : List α)
    (nested : ∀ x, p x = true → q x = true) :
    (tailCounts p draws).1 ≤ (tailCounts q draws).1 := by
  induction draws with
  | nil => simp [tailCounts]
  | cons x rest ih =>
    cases h : p x
    · cases hq : q x <;> simp [tailCounts, h, hq] at * <;> omega
    · have hq := nested x h
      simpa [tailCounts, h, hq] using ih

#print axioms tail_counts_mono
#print axioms grouped_length
#print axioms grouped_length_lower
#print axioms permutation_split
#print axioms tail_counts_bounded
#print axioms interval_inside_iff
end RhoDyn
