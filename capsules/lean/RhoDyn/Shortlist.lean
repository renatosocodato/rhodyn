import Std
namespace RhoDyn

/-- At the cutoff, select x reference members and y other members.
Each count is bounded by the size of its disjoint group. -/
theorem admissible_overlap_count (slots ref other x : Nat) :
    (∃ y, x + y = slots ∧ x ≤ ref ∧ y ≤ other) ↔
      slots - other ≤ x ∧ x ≤ min slots ref := by
  constructor
  · intro ⟨y, hs, hr, ho⟩
    constructor
    · omega
    · exact Nat.le_min.mpr ⟨by omega, hr⟩
  · intro ⟨hl, hh⟩
    have hs := Nat.le_trans hh (Nat.min_le_left slots ref)
    have hr := Nat.le_trans hh (Nat.min_le_right slots ref)
    exact ⟨slots-x, by omega, hr, by omega⟩

theorem cutoff_endpoints (slots ref other : Nat) (capacity : slots ≤ ref + other) :
    ∃ low high, low = slots - other ∧ high = min slots ref ∧
      (∃ y, low+y=slots ∧ low≤ref ∧ y≤other) ∧
      (∃ y, high+y=slots ∧ high≤ref ∧ y≤other) := by
  have feasible : slots-other ≤ min slots ref := Nat.le_min.mpr ⟨by omega, by omega⟩
  exact ⟨slots-other, min slots ref, rfl, rfl,
    (admissible_overlap_count slots ref other _).mpr ⟨Nat.le_refl _, feasible⟩,
    (admissible_overlap_count slots ref other _).mpr ⟨feasible, Nat.le_refl _⟩⟩

def discordance (places fixed overlap : Nat) : Nat := 2 * (places - (fixed + overlap))

theorem discordance_bounds (places fixed slots ref other x y : Nat)
    (hs : x+y=slots) (hr : x≤ref) (ho : y≤other)
    (capacity : fixed + slots ≤ places) :
    discordance places fixed (min slots ref) ≤ discordance places fixed x ∧
      discordance places fixed x ≤ discordance places fixed (slots-other) := by
  rcases (admissible_overlap_count slots ref other x).mp ⟨y, hs, hr, ho⟩ with ⟨hl, hh⟩
  unfold discordance
  have _ : fixed + x ≤ places := by omega
  omega

#print axioms admissible_overlap_count
#print axioms cutoff_endpoints
#print axioms discordance_bounds
end RhoDyn
