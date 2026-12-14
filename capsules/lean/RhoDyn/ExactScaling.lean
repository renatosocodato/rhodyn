import RhoDyn.Residence
namespace RhoDyn

/-- Apply separate affine transformations to time ticks and signal counts. -/
def affineSample (timeScale timeOffset : Nat) (signalScale signalOffset : Int)
    (sample : Nat × Int) : Nat × Int :=
  (timeScale * sample.1 + timeOffset, signalScale * sample.2 + signalOffset)

/-- A positive signal scale preserves the closed-window decision. -/
theorem affine_window (scale offset low high value : Int) (positive : 0 < scale) :
    inWindow (scale * low + offset) (scale * high + offset) (scale * value + offset) =
      inWindow low high value := by
  have monotone (a b : Int) : scale * a ≤ scale * b ↔ a ≤ b :=
    ⟨fun h => Int.le_of_mul_le_mul_left h positive,
      fun h => Int.mul_le_mul_of_nonneg_left h (by omega)⟩
  simp [inWindow, Int.add_le_add_iff_right, monotone]

/-- Every inter-sample duration scales by the time factor. The transformed
    interval inherits the transformed signal at its earlier endpoint. -/
theorem affine_intervals (k b : Nat) (a c : Int) (samples : List (Nat × Int)) :
    intervals (samples.map (affineSample k b a c)) =
      (intervals samples).map (fun i => ⟨k * i.duration, a * i.signal + c⟩) := by
  induction samples with
  | nil => rfl
  | cons first rest ih =>
    cases rest with
    | nil => rfl
    | cons next tail =>
      rcases first with ⟨t, x⟩
      rcases next with ⟨u, y⟩
      simp only [List.map_cons, affineSample, intervals, Nat.add_sub_add_right] at ih ⊢
      rw [ih, Nat.mul_sub]

/-- Equal in-window decisions yield the scaled residence time. -/
theorem affine_residence (k : Nat) (a c : Int) (p q : Int → Bool)
    (decision : ∀ x, q (a * x + c) = p x) (xs : List Interval) :
    residence q (xs.map (fun i => ⟨k * i.duration, a * i.signal + c⟩)) =
      k * residence p xs := by
  induction xs with
  | nil => simp [residence]
  | cons i rest ih =>
    simp only [List.map_cons, residence, decision, ih, Nat.mul_add]
    cases p i.signal <;> simp

/-- A scaled dwell is emitted at the same run boundary when the time scale is positive. -/
theorem affine_dwell (k : Nat) (a c : Int) (p q : Int → Bool)
    (positive : 0 < k) (decision : ∀ x, q (a * x + c) = p x)
    (xs : List Interval) (carry : Nat) :
    dwell q (k * carry) (xs.map (fun i => ⟨k * i.duration, a * i.signal + c⟩)) =
      (dwell p carry xs).map (k * ·) := by
  have zeroProduct : ∀ n, k * n = 0 ↔ n = 0 := by
    intro n
    simp [Nat.mul_eq_zero, Nat.ne_of_gt positive]
  induction xs generalizing carry with
  | nil => by_cases h : carry = 0 <;> simp [dwell, zeroProduct, h]
  | cons i rest ih =>
    have zeroCarry := ih 0
    simp only [Nat.mul_zero] at zeroCarry
    cases h : p i.signal
    · by_cases empty : carry = 0 <;> simp [dwell, decision, h, zeroProduct, zeroCarry, empty]
    · simpa [dwell, decision, h, Nat.mul_add] using ih (carry + i.duration)

/-- Both duration and total exposure scale by the time factor on a trace. -/
theorem affine_trace_times (k b : Nat) (a c low high : Int) (positive : 0 < a)
    (samples : List (Nat × Int)) :
    let scaled := intervals (samples.map (affineSample k b a c))
    let source := intervals samples
    residence (inWindow (a * low + c) (a * high + c)) scaled =
      k * residence (inWindow low high) source ∧
    totalTime scaled = k * totalTime source := by
  dsimp only
  rw [affine_intervals]
  exact ⟨affine_residence _ _ _ _ _ (affine_window a c low high · positive) _,
    affine_residence _ _ _ (fun _ => true) (fun _ => true) (by simp) _⟩

/-- Exact fractional ordering, including ties, survives independent positive
    time scales. Interpret the cross products as fractions when totals are positive. -/
theorem scaled_fraction_order (r t s u k m : Nat) (hk : 0 < k) (hm : 0 < m) :
    (k * r) * (m * u) ≤ (m * s) * (k * t) ↔ r * u ≤ s * t := by
  rw [Nat.mul_mul_mul_comm k r m u, Nat.mul_mul_mul_comm m s k t,
      Nat.mul_comm m k, Nat.mul_le_mul_left_iff (Nat.mul_pos hk hm)]

/-- A strictly ordered timestamp roster has only positive observed intervals. -/
theorem ordered_interval_positive (samples : List (Nat × Int))
    (ordered : samples.Pairwise (fun a b => a.1 < b.1)) :
    ∀ i ∈ intervals samples, 0 < i.duration := by
  induction samples with
  | nil => simp [intervals]
  | cons first rest ih =>
    cases rest with
    | nil => simp [intervals]
    | cons next tail =>
      have step := (List.pairwise_cons.mp ordered).1 next (by simp)
      have tailPositive := ih (List.pairwise_cons.mp ordered).2
      rcases first with ⟨t, x⟩
      rcases next with ⟨u, y⟩
      intro i member
      simp only [intervals, List.mem_cons] at member
      rcases member with rfl | h
      · exact Nat.sub_pos_of_lt step
      · exact tailPositive i h

/-- An affine signal scale preserves the pairwise comparison used for peaks. -/
theorem affine_peak_order (scale offset a b : Int) (positive : 0 < scale) :
    scale * a + offset ≤ scale * b + offset ↔ a ≤ b := by
  rw [Int.add_le_add_iff_right]
  exact ⟨fun h => Int.le_of_mul_le_mul_left h positive,
    fun h => Int.mul_le_mul_of_nonneg_left h (by omega)⟩

#print axioms affine_intervals
#print axioms affine_dwell
#print axioms affine_trace_times
#print axioms scaled_fraction_order
#print axioms ordered_interval_positive
#print axioms affine_peak_order
end RhoDyn
