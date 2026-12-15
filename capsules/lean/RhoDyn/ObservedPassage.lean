import Std
namespace RhoDyn

inductive PassageDirection
  | above
  | below
  deriving DecidableEq

def passageHit (direction : PassageDirection) (threshold value : Int) : Bool :=
  match direction with
  | .above => decide (threshold ≤ value)
  | .below => decide (value ≤ threshold)

/-- First sample satisfying the threshold in the supplied acquisition order.
    Equality counts, including at the first sample. Times are not interpolated. -/
def firstObservedIndex (direction : PassageDirection) (threshold : Int)
    (samples : List (β × Int)) : Option Nat :=
  samples.findIdx? (fun row => passageHit direction threshold row.2)

def firstObservedTime (direction : PassageDirection) (threshold : Int)
    (samples : List (β × Int)) : Option β :=
  (samples.find? (fun row => passageHit direction threshold row.2)).map Prod.fst

theorem first_observed_earliest (direction : PassageDirection) (threshold : Int)
    (samples : List (β × Int)) (index : Nat) :
    firstObservedIndex direction threshold samples = some index ↔
      ∃ h : index < samples.length, passageHit direction threshold (samples[index]).2 ∧
        ∀ j (before : j < index), ¬ passageHit direction threshold
          ((samples[j]'(Nat.lt_trans before h)).2) := by
  exact List.findIdx?_eq_some_iff_getElem

theorem first_observed_time_from_index (direction : PassageDirection) (threshold : Int)
    (samples : List (β × Int)) (index : Nat) (within : index < samples.length)
    (found : firstObservedIndex direction threshold samples = some index) :
    firstObservedTime direction threshold samples = some samples[index].1 := by
  obtain ⟨h, hit, before⟩ := (first_observed_earliest direction threshold samples index).mp found
  have observed : samples.find? (fun row => passageHit direction threshold row.2) =
      some samples[index] := by
    refine List.find?_eq_some_iff_getElem.mpr ⟨hit, index, within, rfl, ?_⟩
    intro j prior
    simpa using before j prior
  simp [firstObservedTime, observed]

theorem first_observed_none (direction : PassageDirection) (threshold : Int)
    (samples : List (β × Int)) :
    firstObservedIndex direction threshold samples = none ↔
      ∀ row ∈ samples, ¬ passageHit direction threshold row.2 := by
  simp [firstObservedIndex, List.findIdx?_eq_none_iff]

theorem first_observed_time_none (direction : PassageDirection) (threshold : Int)
    (samples : List (β × Int)) :
    firstObservedTime direction threshold samples = none ↔
      ∀ row ∈ samples, ¬ passageHit direction threshold row.2 := by
  simp [firstObservedTime, List.find?_eq_none]

/-- Every sample qualifying under the stricter rule also qualifies under the
    relaxed rule, whose first recorded hit is therefore no later in order. -/
theorem first_observed_relaxation (samples : List (β × Int))
    (direction : PassageDirection) (strict relaxed : Int) (index : Nat)
    (nested : match direction with | .above => relaxed ≤ strict | .below => strict ≤ relaxed)
    (found : firstObservedIndex direction strict samples = some index) :
    ∃ earlier ≤ index, firstObservedIndex direction relaxed samples = some earlier := by
  apply List.findIdx?_eq_some_le_of_findIdx?_eq_some _ found
  intro row _ hit
  cases direction <;> simp [passageHit] at nested hit ⊢ <;> omega

/-- A positive integer gain and integer offset applied exactly to both
    signals and the threshold leave the returned sample time unchanged. -/
theorem first_observed_affine (samples : List (β × Int)) (direction : PassageDirection)
    (threshold gain offset : Int) (positive : 0 < gain) :
    firstObservedTime direction (gain * threshold + offset)
      (samples.map fun row => (row.1, gain * row.2 + offset)) =
        firstObservedTime direction threshold samples := by
  induction samples with
  | nil => rfl
  | cons row rest ih =>
    have ordered (x y : Int) : gain * x ≤ gain * y ↔ x ≤ y :=
      ⟨fun h => Int.le_of_mul_le_mul_left h positive,
       fun h => Int.mul_le_mul_of_nonneg_left h (by omega)⟩
    have same : passageHit direction (gain * threshold + offset) (gain * row.2 + offset) =
        passageHit direction threshold row.2 := by
      cases direction <;> simp [passageHit, ordered]
    by_cases hit : passageHit direction threshold row.2 <;>
      simp [firstObservedTime, same, hit] at ih ⊢ <;> assumption

#guard firstObservedTime .above 3 [(0,1), (2,3), (4,2)] == some 2
#guard firstObservedTime .below 2 [(0,3), (2,2), (4,0)] == some 2
#guard firstObservedTime .above 4 [(0,1), (2,3)] == none
#print axioms first_observed_earliest
#print axioms first_observed_time_from_index
#print axioms first_observed_none
#print axioms first_observed_time_none
#print axioms first_observed_relaxation
#print axioms first_observed_affine
end RhoDyn
