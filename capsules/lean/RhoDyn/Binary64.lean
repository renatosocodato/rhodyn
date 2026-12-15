import Std
namespace RhoDyn

/-- All finite binary64 values are integer multiples of 2⁻¹⁰⁷⁴. -/
def binary64LatticeDenominator : Int := 2 ^ 1074

/-- Decode a finite IEEE binary64 word as a signed count on that lattice. -/
def binary64Count (word : Nat) : Option Int :=
  let fraction := word % 2 ^ 52
  let exponent := word / 2 ^ 52 % 2 ^ 11
  let sign := word / 2 ^ 63
  if word ≥ 2 ^ 64 ∨ exponent = 2047 then
    none
  else
    let magnitude := if exponent = 0 then fraction else (2 ^ 52 + fraction) * 2 ^ (exponent - 1)
    some (if sign = 0 then Int.ofNat magnitude else -Int.ofNat magnitude)

/-- Splitting the mantissa, exponent and sign loses no information. -/
theorem binary64_recombine (word : Nat) :
    word % 2 ^ 52 + 2 ^ 52 * (word / 2 ^ 52 % 2 ^ 11) + 2 ^ 63 * (word / 2 ^ 63) = word := by
  change word % 4503599627370496 + 4503599627370496 *
    (word / 4503599627370496 % 2048) + 9223372036854775808 *
    (word / 9223372036854775808) = word
  have lower := Nat.mod_add_div word 4503599627370496
  have upper := Nat.mod_add_div (word / 4503599627370496) 2048
  rw [Nat.div_div_eq_div_mul] at upper
  omega

/-- A positive rescaling between two exact integer lattices preserves order. -/
theorem exact_lattice_order (scale denominator a b u v : Int)
    (scalePos : 0 < scale) (denominatorPos : 0 < denominator)
    (first : scale * a = denominator * u) (second : scale * b = denominator * v) :
    a ≤ b ↔ u ≤ v := by
  constructor
  · intro order
    apply Int.le_of_mul_le_mul_left _ denominatorPos
    rw [← first, ← second]
    exact Int.mul_le_mul_of_nonneg_left order (Int.le_of_lt scalePos)
  · intro order
    apply Int.le_of_mul_le_mul_left _ scalePos
    rw [first, second]
    exact Int.mul_le_mul_of_nonneg_left order (Int.le_of_lt denominatorPos)

/-- The window decision is identical when signal and both bounds agree
    across the two exact lattices. -/
theorem exact_lattice_window (scale denominator low high signal lower upper value : Int)
    (scalePos : 0 < scale) (denominatorPos : 0 < denominator)
    (lowMatch : scale * low = denominator * lower)
    (highMatch : scale * high = denominator * upper)
    (signalMatch : scale * signal = denominator * value) :
    (low ≤ signal ∧ signal ≤ high) ↔ (lower ≤ value ∧ value ≤ upper) :=
  and_congr (exact_lattice_order _ _ _ _ _ _ scalePos denominatorPos lowMatch signalMatch)
    (exact_lattice_order _ _ _ _ _ _ scalePos denominatorPos signalMatch highMatch)

/-- A shared origin cancels in duration comparisons between the two lattices. -/
theorem exact_lattice_gap (scale denominator origin a b u v : Int)
    (first : scale * (a - origin) = denominator * u)
    (second : scale * (b - origin) = denominator * v) :
    scale * (b - a) = denominator * (v - u) := by
  simp only [Int.mul_sub] at first second ⊢
  omega

example : binary64Count 0 = some 0 := by decide
example : binary64Count 0x8000000000000000 = some 0 := by decide
example : binary64Count 1 = some 1 := by decide
example : binary64Count 0x8000000000000001 = some (-1) := by decide
example : binary64Count 0x0010000000000000 = some (2 ^ 52) := by decide
#guard binary64Count 0x3ff0000000000000 == some binary64LatticeDenominator
#guard binary64Count 0xbff0000000000000 == some (-binary64LatticeDenominator)
#guard binary64Count 0x7fefffffffffffff == some ((2 ^ 53 - 1) * 2 ^ 2045)
example : binary64Count 0x7ff0000000000000 = none := by decide
example : binary64Count 0x7ff8000000000000 = none := by decide
example : binary64Count 0x10000000000000000 = none := by decide

#print axioms binary64_recombine
#print axioms exact_lattice_order
#print axioms exact_lattice_gap
#print axioms exact_lattice_window
end RhoDyn
