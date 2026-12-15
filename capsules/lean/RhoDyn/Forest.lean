import Std
namespace RhoDyn

/-- Finite tree model after features and split thresholds have been fixed.
    Leaves can carry a class or the vector of class masses. -/
inductive FiniteTree (α : Type u)
  | leaf (value : α)
  | split (feature : Nat) (threshold : Int) (left right : FiniteTree α)

def evaluateTree (goLeft : Nat → Int → Bool) : FiniteTree α → α
  | .leaf value => value
  | .split feature threshold left right =>
      if goLeft feature threshold then evaluateTree goLeft left else evaluateTree goLeft right

def evaluateThresholdTree (features : Nat → Int) (tree : FiniteTree α) : α :=
  evaluateTree (fun feature threshold => decide (features feature ≤ threshold)) tree

def treeLeaves : FiniteTree α → List α
  | .leaf value => [value]
  | .split _ _ left right => treeLeaves left ++ treeLeaves right

theorem finite_tree_uses_leaf (rule : Nat → Int → Bool) (tree : FiniteTree α) :
    evaluateTree rule tree ∈ treeLeaves tree := by
  induction tree with
  | leaf value => simp [evaluateTree, treeLeaves]
  | split feature threshold left right leftIH rightIH =>
    cases hit : rule feature threshold
    · simp [evaluateTree, treeLeaves, hit, rightIH]
    · simp [evaluateTree, treeLeaves, hit, leftIH]

/-- Comparison agreement along the selected path suffices. Values at splits
    outside that path may differ without changing the returned leaf. -/
def pathAgreement (first second : Nat → Int → Bool) : FiniteTree α → Prop
  | .leaf _ => True
  | .split feature threshold left right =>
      first feature threshold = second feature threshold ∧
        if first feature threshold then pathAgreement first second left
        else pathAgreement first second right

theorem finite_tree_path_agreement (first second : Nat → Int → Bool) (tree : FiniteTree α)
    (agreement : pathAgreement first second tree) :
    evaluateTree first tree = evaluateTree second tree := by
  induction tree with
  | leaf value => rfl
  | split feature threshold left right leftIH rightIH =>
    obtain ⟨hit, tail⟩ := agreement
    cases selected : first feature threshold
    · have h : second feature threshold = false := hit.symm.trans selected
      simp only [selected, Bool.false_eq_true, if_false] at tail
      simpa [evaluateTree, selected, h] using rightIH tail
    · have h : second feature threshold = true := hit.symm.trans selected
      simp only [selected, if_true] at tail
      simpa [evaluateTree, selected, h] using leftIH tail

/-- Ordered training indices for a leave-one-out fold. -/
def leaveOneOutRows (n heldout : Nat) : List Nat :=
  (List.range n).filter (· != heldout)

theorem leave_one_out_rows (n heldout index : Nat) :
    index ∈ leaveOneOutRows n heldout ↔ index < n ∧ index ≠ heldout := by
  simp [leaveOneOutRows]

/-- Changing only the excluded observation cannot change the training list.
    Any subsequent bootstrap that indexes that list sees the same inputs. -/
theorem leave_one_out_agreement (n heldout : Nat) (first second : Nat → α)
    (agreement : ∀ i, i < n → i ≠ heldout → first i = second i) :
    (leaveOneOutRows n heldout).map first = (leaveOneOutRows n heldout).map second := by
  apply List.map_congr_left
  intro i selected
  obtain ⟨inside, included⟩ := (leave_one_out_rows n heldout i).mp selected
  exact agreement i inside included

#guard evaluateThresholdTree (fun _ => 3) (.split 0 3 (.leaf 1) (.leaf 2)) == 1
#guard leaveOneOutRows 5 2 == [0, 1, 3, 4]
#print axioms finite_tree_uses_leaf
#print axioms finite_tree_path_agreement
#print axioms leave_one_out_rows
#print axioms leave_one_out_agreement
end RhoDyn
