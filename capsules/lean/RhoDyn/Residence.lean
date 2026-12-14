import Std
namespace RhoDyn

/-- An interval formed by a sample and its successor. Durations use nonnegative exact ticks. -/
structure Interval where
  duration : Nat
  signal : Int

def residence (inside : Int → Bool) : List Interval → Nat
  | [] => 0
  | i :: rest => (if inside i.signal then i.duration else 0) + residence inside rest

def totalTime : List Interval → Nat := residence (fun _ => true)

def inWindow (low high signal : Int) : Bool := decide (low ≤ signal ∧ signal ≤ high)

theorem residence_append (p : Int → Bool) (a b : List Interval) :
    residence p (a ++ b) = residence p a + residence p b := by
  induction a with
  | nil => simp [residence]
  | cons i rest ih => simp [residence, ih, Nat.add_assoc]

theorem residence_mono (p q : Int → Bool)
    (nested : ∀ s, p s = true → q s = true) (xs : List Interval) :
    residence p xs ≤ residence q xs := by
  induction xs with
  | nil => simp [residence]
  | cons i rest ih =>
    cases hp : p i.signal
    · simp only [residence, hp, Bool.false_eq_true, if_false, Nat.zero_add]
      exact Nat.le_trans ih (Nat.le_add_left _ _)
    · simp [residence, hp, nested _ hp, ih]

theorem residence_le_total (p : Int → Bool) (xs : List Interval) :
    residence p xs ≤ totalTime xs := residence_mono p _ (by simp) xs

theorem nested_window (lo hi outerLo outerHi : Int) (xs : List Interval)
    (hlo : outerLo ≤ lo) (hhi : hi ≤ outerHi) :
    residence (inWindow lo hi) xs ≤ residence (inWindow outerLo outerHi) xs := by
  apply residence_mono
  intro s
  simp only [inWindow, decide_eq_true_eq]
  exact fun h => ⟨by omega, by omega⟩

/-- Merge consecutive accepted intervals using exact durations. -/
def dwell (p : Int → Bool) (carry : Nat) : List Interval → List Nat
  | [] => if carry = 0 then [] else [carry]
  | i :: rest =>
    if p i.signal then dwell p (carry + i.duration) rest
    else if carry = 0 then dwell p 0 rest else carry :: dwell p 0 rest

theorem dwell_sum_acc (p : Int → Bool) (xs : List Interval) (carry : Nat) :
    (dwell p carry xs).sum = carry + residence p xs := by
  induction xs generalizing carry with
  | nil =>
    by_cases h : carry = 0 <;> simp [dwell, residence, h]
  | cons i rest ih =>
    cases h : p i.signal
    · by_cases hc : carry = 0 <;> simp [dwell, residence, h, hc, ih]
    · simp [dwell, residence, h, ih, Nat.add_assoc]

theorem dwell_additivity (p : Int → Bool) (xs : List Interval) :
    (dwell p 0 xs).sum = residence p xs := by
  simpa using dwell_sum_acc p xs 0

/-- Adjacent timestamps and the earlier signal construct the forward intervals. -/
def intervals : List (Nat × Int) → List Interval
  | [] => []
  | [_] => []
  | (t, x) :: (u, y) :: rest => ⟨u - t, x⟩ :: intervals ((u, y) :: rest)

theorem terminal_sample (xs : List (Nat × Int)) (t : Nat) (x y : Int) :
    intervals (xs ++ [(t, x)]) = intervals (xs ++ [(t, y)]) := by
  induction xs with
  | nil => rfl
  | cons first rest ih =>
    cases first
    cases rest with
    | nil => rfl
    | cons h tail =>
      cases h
      simpa only [List.cons_append, intervals, List.cons.injEq, true_and] using ih

/-- A dwell of zero accumulated duration is never emitted. -/
theorem dwell_positive (p : Int → Bool) (xs : List Interval) (carry : Nat)
    (d : Nat) (member : d ∈ dwell p carry xs) : 0 < d := by
  induction xs generalizing carry with
  | nil =>
    by_cases h : carry = 0 <;> simp [dwell, h] at member
    omega
  | cons i rest ih =>
    cases h : p i.signal
    · by_cases hc : carry = 0
      · exact ih 0 (by simpa [dwell, h, hc] using member)
      · simp [dwell, h, hc] at member
        rcases member with rfl | inside
        · omega
        · exact ih 0 inside
    · exact ih (carry + i.duration) (by simpa [dwell, h] using member)

/-- A rejected interval separates two lists without altering either side's dwells. -/
theorem dwell_separator (p : Int → Bool) (pre post : List Interval) (separator : Interval)
    (out : p separator.signal = false) (carry : Nat) :
    dwell p carry (pre ++ separator :: post) = dwell p carry pre ++ dwell p 0 post := by
  induction pre generalizing carry with
  | nil => by_cases h : carry = 0 <;> simp [dwell, h, out]
  | cons i rest ih =>
    cases h : p i.signal
    · by_cases hc : carry = 0 <;> simp [dwell, h, hc, ih]
    · simp [dwell, h, ih]

/-- Accepted intervals increase the accumulator by their total duration. -/
theorem dwell_accept_prefix (p : Int → Bool) (run post : List Interval) (carry : Nat)
    (inside : ∀ i ∈ run, p i.signal = true) :
    dwell p carry (run ++ post) = dwell p (carry + totalTime run) post := by
  induction run generalizing carry with
  | nil => simp [totalTime, residence]
  | cons i rest ih =>
    have head := inside i (by simp)
    have tail : ∀ j ∈ rest, p j.signal = true := fun j hj => inside j (by simp [hj])
    simp [dwell, head, ih _ tail, totalTime, residence, Nat.add_assoc]

/-- A nonempty accepted block of positive intervals emits one dwell. -/
theorem dwell_accepted_block (p : Int → Bool) (run : List Interval)
    (nonempty : run ≠ []) (inside : ∀ i ∈ run, p i.signal = true)
    (positive : ∀ i ∈ run, 0 < i.duration) :
    dwell p 0 run = [totalTime run] := by
  have ticks : 0 < totalTime run := by
    cases run with
    | nil => contradiction
    | cons i rest =>
      have h := positive i (by simp)
      simp [totalTime, residence]
      omega
  have merge := dwell_accept_prefix p run [] 0 inside
  simpa [dwell, Nat.ne_of_gt ticks] using merge

/-- An accepted block between rejected neighbours contributes exactly one maximal dwell.
    At a recording boundary, omit that side's separator and use the accepted-block lemma. -/
theorem dwell_maximal_block (p : Int → Bool) (pre run post : List Interval)
    (left right : Interval) (leftOut : p left.signal = false) (rightOut : p right.signal = false)
    (nonempty : run ≠ []) (inside : ∀ i ∈ run, p i.signal = true)
    (positive : ∀ i ∈ run, 0 < i.duration) :
    dwell p 0 (pre ++ left :: (run ++ right :: post)) =
      dwell p 0 pre ++ [totalTime run] ++ dwell p 0 post := by
  rw [dwell_separator p pre _ left leftOut, dwell_separator p run post right rightOut,
      dwell_accepted_block p run nonempty inside positive, List.append_assoc]

/-- Each emitted dwell is positive and bounded by the residence and observation times. -/
theorem dwell_duration_bounds (p : Int → Bool) (xs : List Interval) (d : Nat)
    (member : d ∈ dwell p 0 xs) : 0 < d ∧ d ≤ residence p xs ∧ d ≤ totalTime xs := by
  have leSum (ds : List Nat) (h : d ∈ ds) : d ≤ ds.sum := by
    induction ds with
    | nil => simp at h
    | cons x rest ih =>
      simp only [List.mem_cons] at h
      rcases h with rfl | tail
      · simp
      · have bound := ih tail
        simp only [List.sum_cons]
        omega
  have bound := leSum _ member
  rw [dwell_additivity] at bound
  exact ⟨dwell_positive p xs 0 d member, bound, Nat.le_trans bound (residence_le_total p xs)⟩

/-- On ordered exact timestamps, adjacent interval durations telescope to the last sample. -/
theorem intervals_telescope (first : Nat × Int) (rest : List (Nat × Int))
    (ordered : (first :: rest).Pairwise (fun a b => a.1 ≤ b.1)) :
    first.1 + totalTime (intervals (first :: rest)) = ((first :: rest).getLastD first).1 := by
  induction rest generalizing first with
  | nil => simp [intervals, totalTime, residence]
  | cons next tail ih =>
    have step := (List.pairwise_cons.mp ordered).1 next (by simp)
    have sorted := (List.pairwise_cons.mp ordered).2
    have remaining := ih next sorted
    rcases first with ⟨t, x⟩
    rcases next with ⟨u, y⟩
    simp only [intervals, totalTime, residence, if_true, List.getLastD_cons]
    simp only [totalTime, List.getLastD_cons] at remaining
    omega

#print axioms intervals_telescope
#print axioms dwell_duration_bounds
#print axioms dwell_maximal_block

#print axioms dwell_positive
#print axioms terminal_sample
#print axioms dwell_additivity
#print axioms nested_window
end RhoDyn
