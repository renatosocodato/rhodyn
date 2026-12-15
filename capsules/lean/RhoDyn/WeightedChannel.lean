import Std
namespace RhoDyn

/-- Exact cumulative-channel choice on a nonnegative lattice. The draw is
    relative to the remaining cumulative interval. A zero rate is skipped
    even when the draw is zero. -/
def weightedChannel (draw : Nat) : List Nat → Option Nat
  | [] => none
  | rate :: rest =>
    if 0 < rate ∧ draw ≤ rate then some 0
    else (weightedChannel (draw - rate) rest).map Nat.succ

def channelPrefix (rates : List Nat) (index : Nat) : Nat := (rates.take index).sum

theorem weighted_channel_exists (rates : List Nat) (draw : Nat)
    (positive : 0 < rates.sum) (below : draw ≤ rates.sum) :
    ∃ index, weightedChannel draw rates = some index := by
  induction rates generalizing draw with
  | nil => simp at positive
  | cons rate rest ih =>
    simp only [List.sum_cons] at positive below
    by_cases first : 0 < rate ∧ draw ≤ rate
    · exact ⟨0, by simp [weightedChannel, first]⟩
    · obtain ⟨index, selected⟩ := ih (draw - rate) (by omega) (by omega)
      exact ⟨index + 1, by simp [weightedChannel, first, selected]⟩

theorem weighted_channel_positive (rates : List Nat) (draw index : Nat)
    (chosen : weightedChannel draw rates = some index) :
    0 < rates[index]?.getD 0 := by
  induction rates generalizing draw index with
  | nil => simp [weightedChannel] at chosen
  | cons rate rest ih =>
    by_cases first : 0 < rate ∧ draw ≤ rate
    · have h : index = 0 := by simpa [weightedChannel, first, eq_comm] using chosen
      subst index
      simpa using first.1
    · cases h : weightedChannel (draw - rate) rest with
      | none => simp [weightedChannel, first, h] at chosen
      | some found =>
        have same : index = found + 1 := by simpa [weightedChannel, first, h, eq_comm] using chosen
        subst index
        simpa using ih (draw - rate) found h

/-- The selected positive channel is the first cumulative endpoint reaching
    the draw. Only the first positive interval also contains a draw of zero. -/
theorem weighted_channel_first (rates : List Nat) (draw index : Nat) :
    weightedChannel draw rates = some index ↔
      0 < rates[index]?.getD 0 ∧
      (channelPrefix rates index = 0 ∨ channelPrefix rates index < draw) ∧
      draw ≤ channelPrefix rates index + rates[index]?.getD 0 := by
  induction rates generalizing draw index with
  | nil => simp [weightedChannel]
  | cons rate rest ih =>
    cases index with
    | zero =>
      by_cases first : 0 < rate ∧ draw ≤ rate
      · simp [weightedChannel, channelPrefix, first, first.1, first.2]
      · cases tail : weightedChannel (draw - rate) rest <;>
          simp [weightedChannel, channelPrefix, first, tail]
    | succ index =>
      have prefix_sum : channelPrefix (rate :: rest) (index + 1) =
          rate + channelPrefix rest index := by simp [channelPrefix]
      simp only [prefix_sum, List.getElem?_cons_succ]
      by_cases first : 0 < rate ∧ draw ≤ rate
      · simp [weightedChannel, first]
        omega
      · have tail : (weightedChannel (draw - rate) rest).map Nat.succ = some (index + 1) ↔
            weightedChannel (draw - rate) rest = some index := by
          cases weightedChannel (draw - rate) rest <;> simp
        simp only [weightedChannel, if_neg first, tail]
        rw [ih]
        omega

/-- The positive integer draws assigned to a channel are its consecutive
    tickets. Their cardinality is the rate, including zero tickets at zero rate. -/
theorem weighted_channel_tickets (rates : List Nat) (index : Nat) :
    let tickets := List.range' (channelPrefix rates index + 1) (rates[index]?.getD 0)
    (∀ draw, draw ∈ tickets ↔ 0 < draw ∧ weightedChannel draw rates = some index) ∧
      tickets.length = rates[index]?.getD 0 := by
  dsimp only
  constructor
  · intro draw
    rw [List.mem_range'_1, weighted_channel_first]
    omega
  · simp

theorem channel_prefix_bound (rates : List Nat) (index : Nat) :
    channelPrefix rates index + rates[index]?.getD 0 ≤ rates.sum := by
  induction rates generalizing index with
  | nil => simp [channelPrefix]
  | cons rate rest ih =>
    cases index with
    | zero => simp [channelPrefix]
    | succ index =>
      simpa [channelPrefix, Nat.add_assoc] using Nat.add_le_add_left (ih index) rate

/-- Each channel's tickets are distinct and lie in the total positive draw
    domain. The first-crossing equivalence makes these lists disjoint. -/
theorem weighted_channel_ticket_domain (rates : List Nat) (index : Nat) :
    let tickets := List.range' (channelPrefix rates index + 1) (rates[index]?.getD 0)
    tickets.Nodup ∧ ∀ draw ∈ tickets, 0 < draw ∧ draw ≤ rates.sum := by
  dsimp only
  refine ⟨List.nodup_range', ?_⟩
  intro draw selected
  have within := List.mem_range'_1.mp selected
  have bound := channel_prefix_bound rates index
  omega

theorem weighted_channel_none_iff (rates : List Nat) (draw : Nat) :
    weightedChannel draw rates = none ↔ rates.sum = 0 ∨ rates.sum < draw := by
  constructor
  · intro noChoice
    by_cases inRange : 0 < rates.sum ∧ draw ≤ rates.sum
    · obtain ⟨index, chosen⟩ := weighted_channel_exists rates draw inRange.1 inRange.2
      simp [noChoice] at chosen
    · omega
  · intro outside
    cases chosen : weightedChannel draw rates with
    | none => rfl
    | some index =>
      have hit := (weighted_channel_first rates draw index).mp chosen
      have bound := channel_prefix_bound rates index
      omega

/-- The channel ticket lists partition the positive draw domain. -/
theorem weighted_channel_ticket_partition (rates : List Nat) (draw : Nat)
    (positive : 0 < draw) (within : draw ≤ rates.sum) :
    let belongs := fun index =>
      draw ∈ List.range' (channelPrefix rates index + 1) (rates[index]?.getD 0)
    ∃ index, belongs index ∧ ∀ other, belongs other → other = index := by
  obtain ⟨index, chosen⟩ := weighted_channel_exists rates draw (by omega) within
  refine ⟨index, (weighted_channel_tickets rates index).1 draw |>.mpr ⟨positive, chosen⟩, ?_⟩
  intro other belongs
  have otherChoice := ((weighted_channel_tickets rates other).1 draw |>.mp belongs).2
  rw [chosen] at otherChoice
  exact (Option.some.inj otherChoice).symm

/-- The comparison at each exact cumulative endpoint, in reaction order. -/
def cumulativeHits (draw cumulative : Nat) : List Nat → List Bool
  | [] => []
  | rate :: rest =>
    decide (0 < rate ∧ draw ≤ cumulative + rate) ::
      cumulativeHits draw (cumulative + rate) rest

private theorem first_cumulative_hit (rates : List Nat) (draw cumulative : Nat)
    (start : cumulative ≤ draw) :
    (cumulativeHits draw cumulative rates).findIdx? id =
      weightedChannel (draw - cumulative) rates := by
  induction rates generalizing cumulative with
  | nil => simp [cumulativeHits, weightedChannel]
  | cons rate rest ih =>
    have head : (0 < rate ∧ draw ≤ cumulative + rate) ↔
        (0 < rate ∧ draw - cumulative ≤ rate) := by omega
    by_cases hit : 0 < rate ∧ draw ≤ cumulative + rate
    · simp [cumulativeHits, weightedChannel, hit, head.mp hit]
    · have miss := mt head.mpr hit
      have advance : cumulative + rate ≤ draw := by omega
      simp [cumulativeHits, weightedChannel, hit, miss, ih _ advance, Nat.sub_sub]

/-- If an evaluator preserves the comparisons at positive cumulative
    endpoints, the first hit agrees with the exact channel. This condition
    is on the comparisons, independent of how the evaluator computes them. -/
theorem weighted_channel_comparisons_agree (rates : List Nat) (draw : Nat)
    (observed : List Bool) (agreement : observed = cumulativeHits draw 0 rates) :
    observed.findIdx? id = weightedChannel draw rates := by
  subst observed
  simpa using first_cumulative_hit rates draw 0 (Nat.zero_le draw)

#guard weightedChannel 0 [0, 0, 2] == some 2
#guard weightedChannel 3 [2, 0, 1] == some 2
#guard weightedChannel 2 [2, 0, 1] == some 0
#print axioms weighted_channel_exists
#print axioms weighted_channel_positive
#print axioms weighted_channel_first
#print axioms weighted_channel_tickets
#print axioms weighted_channel_ticket_domain
#print axioms weighted_channel_comparisons_agree
#print axioms weighted_channel_none_iff
#print axioms weighted_channel_ticket_partition
end RhoDyn
