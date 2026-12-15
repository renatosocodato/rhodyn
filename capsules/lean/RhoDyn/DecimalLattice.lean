import Std
namespace RhoDyn

/-- After decoding a decimal as a signed numerator over a positive
    denominator, accept a lattice key only when scaling is exact. -/
def decimalGridKey (numerator denominator scale : Int) : Option Int :=
  if (numerator * scale) % denominator == 0 then some (numerator * scale / denominator) else none

/-- The returned key represents precisely the input after scaling. This
    characterises both success and refusal without an approximation rule. -/
theorem decimal_grid_key_iff (numerator denominator scale key : Int) (positive : 0 < denominator) :
    decimalGridKey numerator denominator scale = some key ↔
      key * denominator = numerator * scale := by
  constructor
  · intro accepted
    have exactDivision : (numerator * scale) % denominator = 0 := by
      by_cases divisible : (numerator * scale) % denominator = 0
      · exact divisible
      · simp [decimalGridKey, divisible] at accepted
    have same : numerator * scale / denominator = key := by
      simpa [decimalGridKey, exactDivision] using accepted
    rw [← same]
    exact Int.ediv_mul_cancel_of_emod_eq_zero exactDivision
  · intro exactKey
    have nonzero : denominator ≠ 0 := by omega
    simp [decimalGridKey, ← exactKey, Int.mul_ediv_cancel _ nonzero]

/-- Multiplying both components by a common positive factor preserves
    acceptance and its key. This covers trailing decimal zeros. -/
theorem decimal_grid_key_scale (numerator denominator scale factor key : Int)
    (positive : 0 < denominator) (factorPositive : 0 < factor) :
    decimalGridKey (factor * numerator) (factor * denominator) scale = some key ↔
      decimalGridKey numerator denominator scale = some key := by
  rw [decimal_grid_key_iff _ _ _ _ (Int.mul_pos factorPositive positive),
      decimal_grid_key_iff _ _ _ _ positive]
  rw [Int.mul_left_comm key factor denominator, Int.mul_assoc factor numerator scale]
  exact ⟨Int.eq_of_mul_eq_mul_left (by omega : factor ≠ 0), congrArg (factor * ·)⟩

#guard decimalGridKey 7623 10000 10000 == some 7623
#guard decimalGridKey 76231 100000 10000 == none
#guard decimalGridKey (-25) 10 2 == some (-5)
#guard decimalGridKey 5 10000 2000 == some 1
#print axioms decimal_grid_key_iff
#print axioms decimal_grid_key_scale
end RhoDyn
