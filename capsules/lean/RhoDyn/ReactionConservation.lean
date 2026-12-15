import Std
namespace RhoDyn

def linearStateTotal (species : List α) (weight state : α → Int) : Int :=
  (species.map fun id => weight id * state id).sum

def fireExact (state change : α → Int) (count : Nat) (id : α) : Int :=
  state id + Int.ofNat count * change id

theorem weighted_reaction_update (species : List α) (weight state change : α → Int) (count : Nat) :
    linearStateTotal species weight (fireExact state change count) =
      linearStateTotal species weight state + (Int.ofNat count) * linearStateTotal species weight change := by
  induction species with
  | nil => simp [linearStateTotal]
  | cons id rest ih =>
    simp only [linearStateTotal, List.map_cons, List.sum_cons] at ih ⊢
    rw [ih]
    simp only [fireExact, Int.mul_add, Int.mul_left_comm (weight id) (Int.ofNat count)]
    omega

/-- All firings of stoichiometric changes orthogonal to the weights preserve
    the linear total, regardless of the ordering or chosen firing counts. -/
theorem weighted_reaction_sequence (species : List α) (weight state : α → Int)
    (firings : List ((α → Int) × Nat))
    (balanced : ∀ firing ∈ firings, linearStateTotal species weight firing.1 = 0) :
    linearStateTotal species weight
        (firings.foldl (fun x step => fireExact x step.1 step.2) state) =
      linearStateTotal species weight state := by
  induction firings generalizing state with
  | nil => rfl
  | cons step rest ih =>
    simp only [List.foldl_cons]
    rw [ih _ (fun firing present => balanced firing (List.mem_cons_of_mem _ present))]
    rw [weighted_reaction_update, balanced step (by simp)]
    simp

/-- Nonnegative states are exactly those with enough stock to pay for each
    coordinate's signed change. An unconstrained leap need not satisfy this. -/
theorem exact_reaction_stock_iff (state change : α → Int) (count : Nat) (id : α) :
    0 ≤ fireExact state change count id ↔ -(Int.ofNat count * change id) ≤ state id := by
  unfold fireExact
  omega

#print axioms weighted_reaction_update
#print axioms weighted_reaction_sequence
#print axioms exact_reaction_stock_iff
end RhoDyn
