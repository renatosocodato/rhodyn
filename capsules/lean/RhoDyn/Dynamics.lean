import Std
namespace RhoDyn

/-- Exact scaled reserve projection after one controller step. -/
def clipReserve (capacity : Nat) (candidate : Int) : Int :=
  max 0 (min (Int.ofNat capacity) candidate)

theorem clip_reserve_bounds (capacity : Nat) (candidate : Int) :
    0 ≤ clipReserve capacity candidate ∧ clipReserve capacity candidate ≤ Int.ofNat capacity := by
  unfold clipReserve
  have cap : 0 ≤ Int.ofNat capacity := Int.ofNat_nonneg _
  omega

theorem clip_reserve_inside (capacity : Nat) (candidate : Int)
    (lo : 0 ≤ candidate) (hi : candidate ≤ Int.ofNat capacity) :
    clipReserve capacity candidate = candidate := by
  unfold clipReserve
  omega

theorem clip_reserve_idempotent (capacity : Nat) (candidate : Int) :
    clipReserve capacity (clipReserve capacity candidate) = clipReserve capacity candidate :=
  clip_reserve_inside capacity _ (clip_reserve_bounds capacity candidate).1
    (clip_reserve_bounds capacity candidate).2

/-- A reaction with net zero change preserves the sum at any exact count. -/
theorem balanced_reaction_step (left right deltaLeft deltaRight count : Int)
    (balanced : deltaLeft + deltaRight = 0) :
    (left + count * deltaLeft) + (right + count * deltaRight) = left + right := by
  have scaled := congrArg (count * ·) balanced
  change count * (deltaLeft + deltaRight) = count * 0 at scaled
  rw [Int.mul_add, Int.mul_zero] at scaled
  omega

/-- Fixed steps may overshoot the horizon by less than one step. -/
theorem final_leap_time (time step horizon : Nat)
    (before : time < horizon) (crossed : horizon ≤ time + step) :
    horizon ≤ time + step ∧ time + step < horizon + step := by
  omega

/-- The final point of the exact fixed-step observation grid brackets the horizon. -/
theorem observation_grid (horizon step : Nat) (positive : 0 < step) :
    (horizon / step) * step ≤ horizon ∧ horizon < (horizon / step + 1) * step := by
  exact ⟨Nat.div_mul_le_self horizon step,
         (Nat.div_lt_iff_lt_mul positive).mp (Nat.lt_succ_self _)⟩

#print axioms observation_grid
#print axioms clip_reserve_bounds
#print axioms clip_reserve_inside
#print axioms clip_reserve_idempotent
#print axioms balanced_reaction_step
#print axioms final_leap_time
end RhoDyn
