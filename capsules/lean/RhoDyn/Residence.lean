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

#print axioms dwell_positive
#print axioms terminal_sample
#print axioms dwell_additivity
#print axioms nested_window
end RhoDyn
