import Std
namespace RhoDyn

private theorem sum_take_prepend_le (values : List Int) (a : Int) (k : Nat)
    (ordered : (a :: values).Pairwise (· ≤ ·)) (enough : k ≤ values.length) :
    ((a :: values).take k).sum ≤ (values.take k).sum := by
  induction values generalizing a k with
  | nil =>
    simp at enough
    simp [enough]
  | cons x rest ih =>
    cases k with
    | zero => simp
    | succ k =>
      have h := List.pairwise_cons.mp ordered
      have ax := h.1 x (by simp)
      have bound := ih x k h.2 (by simpa using enough)
      simp only [List.take_succ_cons, List.sum_cons]
      omega

/-- Among sublists of a given length, the ascending prefix minimizes the exact sum. -/
theorem ordered_endpoint_min {values chosen : List Int} (sub : chosen.Sublist values)
    (ordered : values.Pairwise (· ≤ ·)) :
    (values.take chosen.length).sum ≤ chosen.sum := by
  induction sub with
  | slnil => simp
  | cons a sub ih =>
    have h := (List.pairwise_cons.mp ordered).2
    exact Int.le_trans (sum_take_prepend_le _ a _ ordered sub.length_le) (ih h)
  | cons₂ a _ ih =>
    have h := ih (List.pairwise_cons.mp ordered).2
    simp only [List.length_cons, List.take_succ_cons, List.sum_cons]
    omega

private theorem sum_negated (xs : List Int) : (xs.map (fun x => -x)).sum = -xs.sum := by
  induction xs with
  | nil => rfl
  | cons a rest ih =>
    simp only [List.map_cons, List.sum_cons, ih]
    omega

private theorem sum_appended (a b : List Int) : (a ++ b).sum = a.sum + b.sum := by
  induction a with
  | nil => simp
  | cons x rest ih =>
    simp only [List.cons_append, List.sum_cons, ih]
    omega

private theorem sum_reversed (xs : List Int) : xs.reverse.sum = xs.sum := by
  induction xs with
  | nil => rfl
  | cons a rest ih =>
    simp only [List.reverse_cons, sum_appended, List.sum_cons, List.sum_nil, ih]
    omega

/-- The suffix maximizes the exact sum for the same sublist length. -/
theorem ordered_endpoint_max {values chosen : List Int} (sub : chosen.Sublist values)
    (ordered : values.Pairwise (· ≤ ·)) :
    chosen.sum ≤ (values.drop (values.length - chosen.length)).sum := by
  have negOrder : (values.reverse.map (fun x => -x)).Pairwise (· ≤ ·) := by
    rw [List.pairwise_map, List.pairwise_reverse]
    exact ordered.imp (fun h => by omega)
  have bound := ordered_endpoint_min (sub.reverse.map (fun x => -x)) negOrder
  simp only [List.length_map, List.length_reverse, ← List.map_take, List.take_reverse,
    sum_negated, sum_reversed] at bound
  omega

/-- The prefix and suffix are both admissible selections and attain the bounds.
    Fixed members may add the same exact sum to all three terms. -/
theorem ordered_endpoint_extrema (values : List Int) (slots : Nat)
    (ordered : values.Pairwise (· ≤ ·)) (enough : slots ≤ values.length) :
    let low := values.take slots
    let high := values.drop (values.length - slots)
    low.Sublist values ∧ high.Sublist values ∧ low.length = slots ∧ high.length = slots ∧
      ∀ chosen : List Int, chosen.Sublist values → chosen.length = slots →
        low.sum ≤ chosen.sum ∧ chosen.sum ≤ high.sum := by
  dsimp only
  refine ⟨List.take_sublist _ _, List.drop_sublist _ _, ?_, ?_, ?_⟩
  · simp [Nat.min_eq_left enough]
  · simp
    omega
  · intro chosen sub length_eq
    simpa [length_eq] using And.intro (ordered_endpoint_min sub ordered) (ordered_endpoint_max sub ordered)

private theorem sum_perm {a b : List Int} (permutation : a.Perm b) : a.sum = b.sum := by
  induction permutation with
  | nil => rfl
  | cons x _ ih => simp [ih]
  | swap x y rest =>
    simp only [List.sum_cons]
    omega
  | trans _ _ left right => exact left.trans right

/-- Sorting and taking either end gives attainable minimal and maximal exact
    endpoint sums for every original candidate order. Duplicate values retain
    their multiplicity because the witnesses are sublists. -/
theorem endpoint_sort_extrema (values : List Int) (slots : Nat) (enough : slots ≤ values.length) :
    let sorted := values.mergeSort (fun a b => decide (a ≤ b))
    let low := (sorted.take slots).sum
    let high := (sorted.drop (sorted.length - slots)).sum
    (∃ chosen : List Int, chosen.Sublist values ∧ chosen.length = slots ∧ chosen.sum = low) ∧
    (∃ chosen : List Int, chosen.Sublist values ∧ chosen.length = slots ∧ chosen.sum = high) ∧
    ∀ chosen : List Int, chosen.Sublist values → chosen.length = slots →
      low ≤ chosen.sum ∧ chosen.sum ≤ high := by
  intro sorted low high
  have perm : sorted.Perm values := List.mergeSort_perm _ _
  have orderedBool : sorted.Pairwise (fun a b => decide (a ≤ b) = true) := by
    exact List.sorted_mergeSort
      (fun a b c ab bc => by simp at *; omega)
      (fun a b => by simp; omega) values
  have ordered : sorted.Pairwise (· ≤ ·) := orderedBool.imp (by simp)
  have ⟨losub, hisub, lolen, hilen, bound⟩ :=
    ordered_endpoint_extrema sorted slots ordered (by simpa [perm.length_eq] using enough)
  obtain ⟨lo, loPerm, loSub⟩ := List.exists_perm_sublist losub perm
  obtain ⟨hi, hiPerm, hiSub⟩ := List.exists_perm_sublist hisub perm
  refine ⟨⟨lo, loSub, loPerm.length_eq.trans lolen, sum_perm loPerm⟩,
    ⟨hi, hiSub, hiPerm.length_eq.trans hilen, sum_perm hiPerm⟩, ?_⟩
  intro chosen sub lengthEq
  obtain ⟨reordered, fromChosen, sortedSub⟩ := List.exists_perm_sublist sub perm.symm
  have both := bound reordered sortedSub (fromChosen.length_eq.trans lengthEq)
  rw [sum_perm fromChosen] at both
  exact both

#print axioms endpoint_sort_extrema
#print axioms ordered_endpoint_extrema
/-- Exact selected-endpoint sums with a fixed contribution and arbitrary
    selection of the specified number of tied occurrences. -/
def endpointSumBounds (fixed : Int) (tied : List Int) (slots : Nat) : Int × Int :=
  let sorted := tied.mergeSort (fun a b => decide (a ≤ b))
  (fixed + (sorted.take slots).sum, fixed + (sorted.drop (sorted.length - slots)).sum)

/-- With independent tie choices on both lists, the difference range is
    attained by pairing the smallest left sum with the largest right sum,
    and conversely. This is the numerator before their shared positive
    list-size and endpoint-scale normalization. -/
theorem endpoint_difference_extrema (fixedLeft fixedRight : Int) (left right : List Int)
    (leftSlots rightSlots : Nat) (leftEnough : leftSlots ≤ left.length)
    (rightEnough : rightSlots ≤ right.length) :
    let l := endpointSumBounds fixedLeft left leftSlots
    let r := endpointSumBounds fixedRight right rightSlots
    (∃ a b : List Int, a.Sublist left ∧ b.Sublist right ∧ a.length = leftSlots ∧ b.length = rightSlots ∧
      fixedLeft + a.sum - (fixedRight + b.sum) = l.1 - r.2) ∧
    (∃ a b : List Int, a.Sublist left ∧ b.Sublist right ∧ a.length = leftSlots ∧ b.length = rightSlots ∧
      fixedLeft + a.sum - (fixedRight + b.sum) = l.2 - r.1) ∧
    ∀ a b : List Int, a.Sublist left → b.Sublist right → a.length = leftSlots → b.length = rightSlots →
      l.1 - r.2 ≤ fixedLeft + a.sum - (fixedRight + b.sum) ∧
        fixedLeft + a.sum - (fixedRight + b.sum) ≤ l.2 - r.1 := by
  dsimp only [endpointSumBounds]
  obtain ⟨⟨llo, llos, llon, lloSum⟩, ⟨lhi, lhis, lhin, lhiSum⟩, leftBound⟩ :=
    endpoint_sort_extrema left leftSlots leftEnough
  obtain ⟨⟨rlo, rlos, rlon, rloSum⟩, ⟨rhi, rhis, rhin, rhiSum⟩, rightBound⟩ :=
    endpoint_sort_extrema right rightSlots rightEnough
  refine ⟨⟨llo, rhi, llos, rhis, llon, rhin, ?_⟩, ⟨lhi, rlo, lhis, rlos, lhin, rlon, ?_⟩, ?_⟩
  · rw [lloSum, rhiSum]
  · rw [lhiSum, rloSum]
  · intro a b as bs an bn
    have := leftBound a as an
    have := rightBound b bs bn
    omega

#print axioms endpoint_difference_extrema

end RhoDyn
