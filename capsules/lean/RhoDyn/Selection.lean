import RhoDyn.Shortlist
namespace RhoDyn

/-- Count elements outside the other selection, in both directions. -/
def symmetricDifferenceCount [DecidableEq α] (a b : List α) : Nat :=
  (a.filter fun x => !decide (x ∈ b)).length +
  (b.filter fun x => !decide (x ∈ a)).length

/-- Selecting candidates from the two disjoint cutoff groups realizes every
    admissible overlap count. Each selected group is a sublist of its pool. -/
theorem admissible_cutoff_sublists (isReference : α → Bool)
    (candidates : List α) (slots overlap : Nat) :
    (∃ members nonmembers : List α,
      members.Sublist (candidates.filter isReference) ∧
      nonmembers.Sublist (candidates.filter fun x => !isReference x) ∧
      members.length = overlap ∧
      (members ++ nonmembers).length = slots) ↔
    slots - (candidates.filter fun x => !isReference x).length ≤ overlap ∧
    overlap ≤ min slots (candidates.filter isReference).length := by
  rw [← admissible_overlap_count]
  constructor
  · intro ⟨a, b, ha, hb, hx, hsum⟩
    exact ⟨b.length, by simpa [← hx] using hsum, by simpa [← hx] using ha.length_le, hb.length_le⟩
  · intro ⟨y, hs, href, hother⟩
    let a := candidates.filter isReference
    let b := candidates.filter fun x => !isReference x
    exact ⟨a.take overlap, b.take y, List.take_sublist _ _, List.take_sublist _ _,
      by simp [a, Nat.min_eq_left href],
      by simpa [a, b, Nat.min_eq_left href, Nat.min_eq_left hother] using hs⟩

/-- The sublists chosen from the two complementary pools have distinct
    identities when the candidate roster does. -/
theorem cutoff_sublists_nodup (isReference : α → Bool) (pool yes no : List α)
    (unique : pool.Nodup) (hy : yes.Sublist (pool.filter isReference))
    (hn : no.Sublist (pool.filter fun x => !isReference x)) :
    (yes ++ no).Nodup := by
  apply List.pairwise_append.mpr
  refine ⟨List.Nodup.sublist (hy.trans List.filter_sublist) unique,
          List.Nodup.sublist (hn.trans List.filter_sublist) unique, ?_⟩
  intro a ha b hb same
  subst b
  have ref := (List.mem_filter.mp (hy.subset ha)).2
  have other := (List.mem_filter.mp (hn.subset hb)).2
  simp [ref] at other

private theorem complementary_filter_lengths (p : α → Bool) (xs : List α) :
    (xs.filter p).length + (xs.filter fun x => !p x).length = xs.length := by
  induction xs with
  | nil => rfl
  | cons x xs ih =>
    cases h : p x <;> simp [h] at * <;> omega

/-- For equal-size lists with the same overlap count in both directions,
    symmetric-difference count equals twice the number of replacements.
    The two overlap counts agree for duplicate-free lists of identities. -/
theorem symmetric_difference_formula [DecidableEq α] (a b : List α)
    (size : a.length = b.length)
    (overlap : (a.filter fun x => decide (x ∈ b)).length =
      (b.filter fun x => decide (x ∈ a)).length) :
    symmetricDifferenceCount a b = 2 * (a.length - (a.filter fun x => decide (x ∈ b)).length) := by
  have ha := complementary_filter_lengths (fun x => decide (x ∈ b)) a
  have hb := complementary_filter_lengths (fun x => decide (x ∈ a)) b
  unfold symmetricDifferenceCount
  omega

def selectedCount (p : α → Bool) (xs : List α) : Nat := (xs.filter p).length

private theorem splitCounts (p q : α → Bool) (xs : List α) :
    selectedCount (fun a => p a && q a) xs + selectedCount (fun a => p a && !q a) xs =
      selectedCount p xs ∧
    selectedCount (fun a => p a && q a) xs ≤ selectedCount q xs ∧
    selectedCount (fun a => p a && !q a) xs ≤ selectedCount (fun a => !q a) xs ∧
    selectedCount (fun a => p a != q a) xs + 2 * selectedCount (fun a => p a && q a) xs =
      selectedCount p xs + selectedCount q xs := by
  induction xs with
  | nil => simp [selectedCount]
  | cons a xs ih =>
    cases hp : p a <;> cases hq : q a <;> simp [selectedCount, hp, hq] at * <;> omega

/-- On a duplicate-free roster, counting disagreeing membership masks gives
    the cardinality of the symmetric difference of the selections. -/
theorem roster_discordance (p q : α → Bool) (roster : List α) :
    selectedCount (fun i => p i != q i) roster +
      2 * selectedCount (fun i => p i && q i) roster =
      selectedCount p roster + selectedCount q roster :=
  (splitCounts p q roster).2.2.2

/-- Materializing both masks as lists yields the same disagreement count.
    No extra occurrence is created because both filters share the roster. -/
theorem roster_symmetric_difference [DecidableEq α] (p q : α → Bool) (xs : List α) :
    symmetricDifferenceCount (xs.filter p) (xs.filter q) =
      selectedCount (fun i => p i != q i) xs := by
  unfold symmetricDifferenceCount selectedCount
  rw [List.filter_filter, List.filter_filter]
  have first : xs.filter (fun a => !decide (a ∈ xs.filter q) && p a) =
      xs.filter (fun a => p a && !q a) := by
    apply List.filter_congr
    intro a ha
    cases hp : p a <;> cases hq : q a <;> simp [ha, hp, hq]
  have second : xs.filter (fun a => !decide (a ∈ xs.filter p) && q a) =
      xs.filter (fun a => !p a && q a) := by
    apply List.filter_congr
    intro a ha
    cases hp : p a <;> cases hq : q a <;> simp [ha, hp, hq]
  rw [first, second]
  clear first second
  induction xs with
  | nil => rfl
  | cons a xs ih =>
    cases hp : p a <;> cases hq : q a <;> simp [hp, hq] <;> omega

/-- Bound every realized selection using its fixed, tied, and excluded rosters.
    The roster is duplicate-free so each count measures distinct identities. -/
theorem selection_bounds (p q : α → Bool) (forced tied excluded : List α) (k : Nat)
    (_unique : (forced ++ tied ++ excluded).Nodup)
    (hf : ∀ a ∈ forced, p a = true) (he : ∀ a ∈ excluded, p a = false)
    (hp : selectedCount p (forced ++ tied ++ excluded) = k)
    (hq : selectedCount q (forced ++ tied ++ excluded) = k) :
    let slots := selectedCount p tied
    let fixed := selectedCount q forced
    let ref := selectedCount q tied
    let other := selectedCount (fun a => !q a) tied
    let d := selectedCount (fun a => p a != q a) (forced ++ tied ++ excluded)
    discordance k fixed (min slots ref) ≤ d ∧ d ≤ discordance k fixed (slots-other) := by
  have hf' : forced.filter (fun a => p a && q a) = forced.filter q := by
    apply List.filter_congr
    intro a ha
    simp [hf a ha]
  have he' : excluded.filter (fun a => p a && q a) = [] := by
    apply List.filter_eq_nil_iff.mpr
    intro a ha
    simp [he a ha]
  have size : selectedCount q forced + selectedCount p tied ≤ k := by
    have le : (forced.filter q).length ≤ forced.length := List.filter_sublist.length_le
    simp [selectedCount, List.filter_append, List.filter_eq_self.mpr hf] at hp
    unfold selectedCount
    omega
  obtain ⟨hs, hr, ho, _⟩ := splitCounts p q tied
  have bound := discordance_bounds k (selectedCount q forced) (selectedCount p tied) _ _ _ _ hs hr ho size
  have eq := roster_discordance p q (forced ++ tied ++ excluded)
  rw [hp, hq] at eq
  have hd : selectedCount (fun a => p a != q a) (forced ++ tied ++ excluded) =
      discordance k (selectedCount q forced) (selectedCount (fun a => p a && q a) tied) := by
    simp [selectedCount, List.filter_append, hf', he', discordance] at eq ⊢
    omega
  simpa only [hd] using bound

theorem materialized_selection_bounds [DecidableEq α] (p q : α → Bool)
    (forced tied excluded : List α) (k : Nat)
    (unique : (forced ++ tied ++ excluded).Nodup)
    (hf : ∀ a ∈ forced, p a = true) (he : ∀ a ∈ excluded, p a = false)
    (hp : selectedCount p (forced ++ tied ++ excluded) = k)
    (hq : selectedCount q (forced ++ tied ++ excluded) = k) :
    let roster := forced ++ tied ++ excluded
    let d := symmetricDifferenceCount (roster.filter p) (roster.filter q)
    discordance k (selectedCount q forced) (min (selectedCount p tied) (selectedCount q tied)) ≤ d ∧
    d ≤ discordance k (selectedCount q forced)
      (selectedCount p tied - selectedCount (fun a => !q a) tied) := by
  dsimp only
  rw [roster_symmetric_difference]
  exact selection_bounds p q forced tied excluded k unique hf he hp hq

#print axioms materialized_selection_bounds
#print axioms cutoff_sublists_nodup
#print axioms roster_symmetric_difference
#print axioms selection_bounds
#print axioms roster_discordance
#print axioms admissible_cutoff_sublists
#print axioms symmetric_difference_formula
end RhoDyn
