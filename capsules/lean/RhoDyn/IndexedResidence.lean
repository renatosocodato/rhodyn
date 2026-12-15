import RhoDyn.Residence
import RhoDyn.RankStability

namespace RhoDyn

/-- An interval between two retained samples. AdjacentGrid keeps the
    original grid only. The bridge policy joins consecutive retained samples. -/
def indexedIntervals (bridge : Bool) : List (Nat × Int) → List Interval
  | (t, x) :: (u, y) :: rest =>
    let tail := indexedIntervals bridge ((u, y) :: rest)
    if bridge || u == t + 1 then ⟨u - t, x⟩ :: tail else tail
  | _ => []

theorem indexed_bridge_eq (samples : List (Nat × Int)) :
    indexedIntervals true samples = intervals samples := by
  induction samples with
  | nil => rfl
  | cons first rest ih =>
    cases rest with
    | nil => rfl
    | cons next tail =>
      rcases first with ⟨t, x⟩
      rcases next with ⟨u, y⟩
      simp only [indexedIntervals, Bool.true_or, if_true, intervals, ih]

/-- Every retained adjacent interval is present in the bridged analysis,
    with its original duration and left endpoint signal. -/
theorem indexed_adjacent_sublist (samples : List (Nat × Int)) :
    (indexedIntervals false samples).Sublist (intervals samples) := by
  induction samples with
  | nil => exact List.Sublist.refl []
  | cons first rest ih =>
    cases rest with
    | nil => exact List.Sublist.refl []
    | cons next tail =>
      rcases first with ⟨t, x⟩
      rcases next with ⟨u, y⟩
      simp only [indexedIntervals, Bool.false_or, intervals]
      split
      · exact List.Sublist.cons₂ _ ih
      · exact List.Sublist.cons _ ih

private theorem residence_sublist_mono (inside : Int → Bool)
    {small large : List Interval} (sub : small.Sublist large) :
    residence inside small ≤ residence inside large := by
  induction sub with
  | slnil => simp [residence]
  | cons interval _ ih =>
    cases hit : inside interval.signal <;> simp [residence, hit] <;> omega
  | cons₂ interval _ ih =>
    cases hit : inside interval.signal <;> simp [residence, hit, ih]

/-- On the same supplied samples, only bridging can add time or residence.
    This is an absolute-duration statement and has no fraction conclusion. -/
theorem indexed_adjacent_duration_le (inside : Int → Bool) (samples : List (Nat × Int)) :
    residence inside (indexedIntervals false samples) ≤
      residence inside (indexedIntervals true samples) := by
  rw [indexed_bridge_eq]
  exact residence_sublist_mono inside (indexed_adjacent_sublist samples)

/-- Appending retained observations does not remove any earlier interval. -/
theorem indexed_prefix_sublist (bridge : Bool) (initial suffix : List (Nat × Int)) :
    (indexedIntervals bridge initial).Sublist (indexedIntervals bridge (initial ++ suffix)) := by
  induction initial with
  | nil => exact List.nil_sublist _
  | cons first rest ih =>
    cases rest with
    | nil => exact List.nil_sublist _
    | cons next tail =>
      rcases first with ⟨t, x⟩
      rcases next with ⟨u, y⟩
      simp only [List.cons_append, indexedIntervals]
      split
      · exact List.Sublist.cons₂ _ ih
      · exact ih

theorem indexed_prefix_duration_le (inside : Int → Bool) (bridge : Bool)
    (initial suffix : List (Nat × Int)) :
    residence inside (indexedIntervals bridge initial) ≤
      residence inside (indexedIntervals bridge (initial ++ suffix)) :=
  residence_sublist_mono inside (indexed_prefix_sublist bridge initial suffix)

/-- A weak cutoff allows equality between selected and excluded scores. -/
def WeakCutoff (roster : List α) (selected : α → Bool) (score : α → Int) : Prop :=
  ∀ a ∈ roster, ∀ b ∈ roster, selected a = true → selected b = false → score b ≤ score a

/-- Independent closed score intervals admit a proposed shortlist exactly
    when each selected upper bound is at least every excluded lower bound. -/
theorem interval_cutoff_possible (roster : List α) (selected : α → Bool)
    (lower upper : α → Int) (ordered : ∀ a ∈ roster, lower a ≤ upper a) :
    (∃ score : α → Int, (∀ a ∈ roster, lower a ≤ score a ∧ score a ≤ upper a) ∧
        WeakCutoff roster selected score) ↔
      (∀ a ∈ roster, ∀ b ∈ roster, selected a = true → selected b = false → lower b ≤ upper a) := by
  constructor
  · rintro ⟨score, ranges, cutoff⟩ a ha b hb sa sb
    exact Int.le_trans (ranges b hb).1 (Int.le_trans (cutoff a ha b hb sa sb) (ranges a ha).2)
  · intro separated
    let extreme := fun a => if selected a then upper a else lower a
    refine ⟨extreme, ?_, ?_⟩
    · intro a ha
      cases h : selected a <;> simp [extreme, h, ordered a ha]
    · intro a ha b hb sa sb
      simpa [extreme, sa, sb] using separated a ha b hb sa sb

/-- Executable test for a fixed membership under independent score bounds. -/
def intervalCutoffCheck (roster : List α) (selected : α → Bool) (lower upper : α → Int) : Bool :=
  roster.all (fun a => if selected a then roster.all (fun b =>
    if selected b then true else decide (lower b ≤ upper a)) else true)

theorem interval_cutoff_check_iff (roster : List α) (selected : α → Bool) (lower upper : α → Int)
    (ordered : ∀ a ∈ roster, lower a ≤ upper a) :
    intervalCutoffCheck roster selected lower upper = true ↔
      ∃ score : α → Int, (∀ a ∈ roster, lower a ≤ score a ∧ score a ≤ upper a) ∧
        WeakCutoff roster selected score := by
  rw [interval_cutoff_possible roster selected lower upper ordered]
  simp only [intervalCutoffCheck, List.all_eq_true]
  constructor
  · intro test a ha b hb sa sb
    have row : (roster.all fun x => if selected x then true else decide (lower x ≤ upper a)) = true := by
      simpa only [sa, if_true] using test a ha
    have cell := List.all_eq_true.mp row b hb
    simpa [sb] using cell
  · intro feasible a ha
    cases sa : selected a
    · simp [sa]
    · simp only [sa, if_true, List.all_eq_true]
      intro b hb
      cases sb : selected b
      · simp [sb, feasible a ha b hb sa sb]
      · simp [sb]

#print axioms indexed_adjacent_sublist
#print axioms indexed_adjacent_duration_le
#print axioms indexed_prefix_duration_le
#print axioms interval_cutoff_possible
#print axioms interval_cutoff_check_iff
end RhoDyn
