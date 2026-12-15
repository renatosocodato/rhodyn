import RhoDyn.Selection
namespace RhoDyn

/-- Each selected identity has a strictly higher score than each excluded identity. -/
def StrictCutoff (roster : List α) (selected : α → Bool) (score : α → Int) : Prop :=
  ∀ a ∈ roster, ∀ b ∈ roster, selected a = true → selected b = false → score b < score a

private theorem filter_count_mono (roster : List α) (p q : α → Bool)
    (contained : ∀ a ∈ roster, p a = true → q a = true) :
    selectedCount p roster ≤ selectedCount q roster := by
  induction roster with
  | nil => simp [selectedCount]
  | cons a rest ih =>
    have tail := ih (fun x hx => contained x (by simp [hx]))
    cases hp : p a
    · cases hq : q a <;> simp [selectedCount, hp, hq] at * <;> omega
    · have hq := contained a (by simp) hp
      simp [selectedCount,hp,hq] at *
      omega

private theorem filter_count_strict (roster : List α) (p q : α → Bool)
    (contained : ∀ a ∈ roster, p a = true → q a = true)
    (x : α) (member : x ∈ roster) (hp : p x = false) (hq : q x = true) :
    selectedCount p roster < selectedCount q roster := by
  induction roster with
  | nil => simp at member
  | cons a rest ih =>
    have tail : ∀ z ∈ rest, p z = true → q z = true :=
      fun z hz => contained z (by simp [hz])
    rcases List.mem_cons.mp member with rfl | inTail
    · have bound := filter_count_mono rest p q tail
      simp [selectedCount,hp,hq] at *
      omega
    · have strict := ih tail inTail
      cases pa : p a
      · cases qa : q a <;> simp [selectedCount,pa,qa] at * <;> omega
      · have qa := contained a (by simp) pa
        simp [selectedCount,pa,qa] at *
        omega

/-- A separated cutoff determines the membership of every fixed-size ranking
    in which selected scores are at least as high as excluded scores. -/
theorem separated_cutoff_unique (roster : List α) (p q : α → Bool) (score : α → Int)
    (separated : StrictCutoff roster p score)
    (valid : ∀ a ∈ roster, ∀ b ∈ roster, q a = true → q b = false → score b ≤ score a)
    (size : selectedCount p roster = selectedCount q roster) :
    ∀ a ∈ roster, p a = q a := by
  have contains : ∀ a ∈ roster, p a = true → q a = true := by
    intro a ha hp
    cases hq : q a
    · have reverseContained : ∀ b ∈ roster, q b = true → p b = true := by
        intro b hb chosen
        cases excluded : p b
        · have first := separated a ha b hb hp excluded
          have second := valid b hb a ha chosen hq
          omega
        · rfl
      have impossible := filter_count_strict roster q p reverseContained a ha hq hp
      omega
    · rfl
  intro a ha
  cases hp : p a
  · cases hq : q a
    · rfl
    · have impossible := filter_count_strict roster p q contains a ha hp hq
      omega
  · exact (contains a ha hp).symm

/-- A lower envelope on the selected side and an upper envelope on the excluded
    side imply strict separation for every score function within the envelopes. -/
theorem envelope_cutoff (roster : List α) (selected : α → Bool)
    (lower upper score : α → Int)
    (bounded : ∀ a ∈ roster, lower a ≤ score a ∧ score a ≤ upper a)
    (gap : ∀ a ∈ roster, ∀ b ∈ roster, selected a = true → selected b = false → upper b < lower a) :
    StrictCutoff roster selected score := by
  intro a ha b hb chosen excluded
  have ab := gap a ha b hb chosen excluded
  have al := (bounded a ha).1
  have bu := (bounded b hb).2
  omega

/-- The selected mask is the unique fixed-size membership for any admissible
    realization of the score envelopes. This leaves ordering inside either
    side of the cutoff unrestricted. -/
theorem envelope_membership_unique (roster : List α) (selected candidate : α → Bool)
    (lower upper score : α → Int)
    (bounded : ∀ a ∈ roster, lower a ≤ score a ∧ score a ≤ upper a)
    (gap : ∀ a ∈ roster, ∀ b ∈ roster, selected a = true → selected b = false → upper b < lower a)
    (ranked : ∀ a ∈ roster, ∀ b ∈ roster, candidate a = true → candidate b = false → score b ≤ score a)
    (size : selectedCount selected roster = selectedCount candidate roster) :
    ∀ a ∈ roster, selected a = candidate a :=
  separated_cutoff_unique roster selected candidate score
    (envelope_cutoff roster selected lower upper score bounded gap) ranked size

/-- All scores above the cutoff must be selected. Ties at the cutoff can
    fill the remaining slots. -/
def CutoffMembership (roster : List α) (selected : α → Bool)
    (score : α → Int) (cutoff : Int) (size : Nat) : Prop :=
  selectedCount selected roster = size ∧
  ∀ a ∈ roster, (cutoff < score a → selected a = true) ∧
    (selected a = true → cutoff ≤ score a)

/-- Comparisons to the two cutoff scores determine the same classes by
    identity, even when some identities tie across the selection boundary. -/
theorem cutoff_classes_agree (roster : List α) (first second : α → Int)
    (c d : Int)
    (compare : ∀ a ∈ roster, (first a ≤ c ↔ second a ≤ d) ∧
      (c ≤ first a ↔ d ≤ second a)) :
    roster.filter (fun a => decide (c < first a)) =
      roster.filter (fun a => decide (d < second a)) ∧
    roster.filter (fun a => decide (first a = c)) =
      roster.filter (fun a => decide (second a = d)) := by
  constructor
  · apply List.filter_congr
    intro a ha
    have order := (compare a ha).1
    have above : c < first a ↔ d < second a := by omega
    simp [above]
  · apply List.filter_congr
    intro a ha
    have ⟨le, ge⟩ := compare a ha
    have tied : first a = c ↔ second a = d := by omega
    simp [tied]

/-- A valid cutoff contains the requested rank in the block of equal scores.
    This condition excludes arbitrary thresholds and propagates across score
    representations whenever the cutoff classes agree. -/
def CutoffContainsRank (roster : List α) (score : α → Int) (cutoff : Int)
    (size : Nat) : Prop :=
  let above := selectedCount (fun a => decide (cutoff < score a)) roster
  let tied := selectedCount (fun a => decide (score a = cutoff)) roster
  above < size ∧ size ≤ above + tied

theorem cutoff_rank_agrees (roster : List α) (first second : α → Int)
    (c d : Int) (size : Nat)
    (compare : ∀ a ∈ roster, (first a ≤ c ↔ second a ≤ d) ∧
      (c ≤ first a ↔ d ≤ second a)) :
    CutoffContainsRank roster first c size ↔ CutoffContainsRank roster second d size := by
  obtain ⟨above, tied⟩ := cutoff_classes_agree roster first second c d compare
  simp only [CutoffContainsRank, selectedCount, above, tied]

/-- With the same classes and list size, both score representations admit
    the same selections, even if a tie leaves several selections possible. -/
theorem cutoff_membership_agrees (roster : List α) (selected : α → Bool)
    (first second : α → Int) (c d : Int) (size : Nat)
    (compare : ∀ a ∈ roster, (first a ≤ c ↔ second a ≤ d) ∧
      (c ≤ first a ↔ d ≤ second a)) :
    CutoffMembership roster selected first c size ↔
      CutoffMembership roster selected second d size := by
  unfold CutoffMembership
  apply and_congr_right
  intro _
  constructor <;> intro ranked a ha
  · obtain ⟨le, ge⟩ := compare a ha
    exact ⟨fun above => (ranked a ha).1 (by omega),
      fun chosen => ge.mp ((ranked a ha).2 chosen)⟩
  · obtain ⟨le, ge⟩ := compare a ha
    exact ⟨fun above => (ranked a ha).1 (by omega),
      fun chosen => ge.mpr ((ranked a ha).2 chosen)⟩

#print axioms cutoff_classes_agree
#print axioms cutoff_rank_agrees
#print axioms cutoff_membership_agrees
#print axioms separated_cutoff_unique
#print axioms envelope_membership_unique
private theorem cutoff_partition_count (roster : List α) (score : α → Int) (cutoff : Int) :
    selectedCount (fun a => decide (cutoff < score a)) roster +
      selectedCount (fun a => decide (score a = cutoff)) roster =
        selectedCount (fun a => decide (cutoff ≤ score a)) roster := by
  induction roster with
  | nil => rfl
  | cons a xs ih =>
    rcases Int.lt_trichotomy (score a) cutoff with lt | eq | gt
    · have h₁ : ¬ cutoff < score a := by omega
      have h₂ : score a ≠ cutoff := by omega
      have h₃ : ¬ cutoff ≤ score a := by omega
      simp [selectedCount, h₁, h₂, h₃] at ih ⊢
      omega
    · simp [selectedCount, eq] at ih ⊢
      omega
    · have h₁ : cutoff ≤ score a := by omega
      have h₂ : score a ≠ cutoff := by omega
      simp [selectedCount, gt, h₁, h₂] at ih ⊢
      omega

private theorem cutoff_values_ordered (roster : List α) (score : α → Int)
    (first second : Int) (size : Nat)
    (left : CutoffContainsRank roster score first size)
    (right : CutoffContainsRank roster score second size) :
    second ≤ first := by
  by_cases order : second ≤ first
  · exact order
  · have contained := filter_count_mono roster
        (fun a => decide (second ≤ score a)) (fun a => decide (first < score a))
        (fun a _ member => by
          have lower := of_decide_eq_true member
          exact decide_eq_true (by omega))
    simp only [CutoffContainsRank] at left right
    rw [cutoff_partition_count] at right
    omega

/-- A rank can belong to only one score class, even when many identities tie. -/
theorem rank_cutoff_value_unique (roster : List α) (score : α → Int)
    (first second : Int) (size : Nat)
    (left : CutoffContainsRank roster score first size)
    (right : CutoffContainsRank roster score second size) : first = second :=
  Int.le_antisymm (cutoff_values_ordered roster score second first size right left)
    (cutoff_values_ordered roster score first second size left right)

#print axioms rank_cutoff_value_unique
end RhoDyn
