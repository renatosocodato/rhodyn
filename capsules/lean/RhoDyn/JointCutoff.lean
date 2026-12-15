import RhoDyn.Selection
namespace RhoDyn

/-- Capacities for the three classes in which at least one selection is optional. -/
structure JointCutoffCapacity where
  leftSlots : Nat
  rightSlots : Nat
  leftTiedRightFixed : Nat
  rightTiedLeftFixed : Nat
  sharedTied : Nat
  deriving DecidableEq

/-- Counts of jointly selected identities in those three classes. -/
structure JointOverlapAllocation where
  leftOnlyOptional : Nat
  rightOnlyOptional : Nat
  bothOptional : Nat

def JointOverlapAllocation.total (a : JointOverlapAllocation) : Nat :=
  a.leftOnlyOptional + a.rightOnlyOptional + a.bothOptional

def JointOverlapAllocation.Feasible (a : JointOverlapAllocation) (c : JointCutoffCapacity) : Prop :=
  a.leftOnlyOptional ≤ c.leftTiedRightFixed ∧
  a.rightOnlyOptional ≤ c.rightTiedLeftFixed ∧
  a.bothOptional ≤ c.sharedTied ∧
  a.leftOnlyOptional + a.bothOptional ≤ c.leftSlots ∧
  a.rightOnlyOptional + a.bothOptional ≤ c.rightSlots

/-- The order used by Julia: first take overlaps with the other ranking's fixed
    selections and then use the remaining slots for jointly tied identities. -/
def greedyOverlap (c : JointCutoffCapacity) : JointOverlapAllocation :=
  let x := min c.leftSlots c.leftTiedRightFixed
  let y := min c.rightSlots c.rightTiedLeftFixed
  ⟨x, y, min (min (c.leftSlots - x) (c.rightSlots - y)) c.sharedTied⟩

theorem greedy_overlap_feasible (c : JointCutoffCapacity) : (greedyOverlap c).Feasible c := by
  rcases c with ⟨s, t, a, b, d⟩
  simp only [greedyOverlap, JointOverlapAllocation.Feasible]
  omega

/-- The three independent upper bounds are determined by the two slot budgets
    and the capacity of the shared tie class. The greedy allocation reaches one. -/
theorem greedy_overlap_optimal (c : JointCutoffCapacity) (a : JointOverlapAllocation)
    (feasible : a.Feasible c) : a.total ≤ (greedyOverlap c).total := by
  rcases c with ⟨s, t, xCap, yCap, zCap⟩
  rcases a with ⟨x, y, z⟩
  simp only [greedyOverlap, JointOverlapAllocation.Feasible, JointOverlapAllocation.total] at *
  omega

/-- Complete allocation of the optional slots. The two values outside the
    other's candidate set can fill slots but do not increase overlap. -/
def jointOverlapPossible (c : JointCutoffCapacity) (leftOutside rightOutside total : Nat) : Prop :=
  ∃ x y i j z,
    x ≤ c.leftTiedRightFixed ∧ y ≤ c.rightTiedLeftFixed ∧
    x + i ≤ c.leftSlots ∧ c.leftSlots ≤ x + i + leftOutside ∧
    y + j ≤ c.rightSlots ∧ c.rightSlots ≤ y + j + rightOutside ∧
    z ≤ i ∧ z ≤ j ∧ i + j ≤ c.sharedTied + z ∧ total = x + y + z

/-- If the complete tie classes have enough slots, greedy's overlap is
    attainable while filling both lists. The shared tie selections can be
    nested, since each selects a prefix of that class of identities. -/
theorem greedy_overlap_attainable (c : JointCutoffCapacity) (leftOutside rightOutside : Nat)
    (leftEnough : c.leftSlots ≤ c.leftTiedRightFixed + c.sharedTied + leftOutside)
    (rightEnough : c.rightSlots ≤ c.rightTiedLeftFixed + c.sharedTied + rightOutside) :
    jointOverlapPossible c leftOutside rightOutside (greedyOverlap c).total := by
  rcases c with ⟨s, t, a, b, d⟩
  change s ≤ a + d + leftOutside at leftEnough
  change t ≤ b + d + rightOutside at rightEnough
  let x := min s a
  let y := min t b
  let i := min (s - x) d
  let j := min (t - y) d
  let z := min (min (s - x) (t - y)) d
  refine ⟨x, y, i, j, z, ?_⟩
  simp only [greedyOverlap, JointOverlapAllocation.total]
  dsimp [x, y, i, j, z]
  repeat' apply And.intro
  all_goals omega

theorem joint_overlap_maximum (c : JointCutoffCapacity) (leftOutside rightOutside : Nat)
    (leftEnough : c.leftSlots ≤ c.leftTiedRightFixed + c.sharedTied + leftOutside)
    (rightEnough : c.rightSlots ≤ c.rightTiedLeftFixed + c.sharedTied + rightOutside) :
    jointOverlapPossible c leftOutside rightOutside (greedyOverlap c).total ∧
    ∀ observed, jointOverlapPossible c leftOutside rightOutside observed →
      observed ≤ (greedyOverlap c).total := by
  refine ⟨greedy_overlap_attainable c leftOutside rightOutside leftEnough rightEnough, ?_⟩
  intro observed possible
  rcases possible with ⟨x, y, i, j, z, hx, hy, hl, _, hr, _, hzi, hzj, capacity, rfl⟩
  have hz : z ≤ c.sharedTied := by omega
  have hleft : x + z ≤ c.leftSlots := by omega
  have hright : y + z ≤ c.rightSlots := by omega
  exact greedy_overlap_optimal c ⟨x, y, z⟩ ⟨hx, hy, hz, hleft, hright⟩

/-- The extra cells of the cutoff table needed for the right complement.
    Cells excluded by the left ranking never enter the overlap. -/
structure JointCutoffTable where
  capacity : JointCutoffCapacity
  leftOutside : Nat
  rightOutside : Nat
  bothFixed : Nat
  leftFixedRightExcluded : Nat
  deriving DecidableEq

def JointCutoffTable.leftSize (c : JointCutoffTable) : Nat :=
  c.bothFixed + c.capacity.rightTiedLeftFixed + c.leftFixedRightExcluded + c.capacity.leftSlots

def JointCutoffTable.maxOverlap (c : JointCutoffTable) : Nat :=
  c.bothFixed + (greedyOverlap c.capacity).total

def JointCutoffTable.Possible (c : JointCutoffTable) (overlap : Nat) : Prop :=
  ∃ optional, jointOverlapPossible c.capacity c.leftOutside c.rightOutside optional ∧
    overlap = c.bothFixed + optional

def JointCutoffTable.Enough (c : JointCutoffTable) : Prop :=
  c.capacity.leftSlots ≤ c.capacity.leftTiedRightFixed + c.capacity.sharedTied + c.leftOutside ∧
  c.capacity.rightSlots ≤ c.capacity.rightTiedLeftFixed + c.capacity.sharedTied + c.rightOutside

/-- Swap fixed and excluded classes on the right, and fill the remaining tied slots. -/
def JointCutoffTable.rightComplement (c : JointCutoffTable) : JointCutoffTable :=
  let a := c.capacity
  ⟨{a with rightSlots := a.rightTiedLeftFixed + a.sharedTied + c.rightOutside - a.rightSlots,
           leftTiedRightFixed := c.leftOutside},
   a.leftTiedRightFixed, c.rightOutside, c.leftFixedRightExcluded, c.bothFixed⟩

private theorem right_complement_enough (c : JointCutoffTable) (h : c.Enough) :
    c.rightComplement.Enough := by
  simp only [JointCutoffTable.Enough, JointCutoffTable.rightComplement] at *
  omega

private theorem right_complement_involution (c : JointCutoffTable) (h : c.Enough) :
    c.rightComplement.rightComplement = c := by
  rcases c with ⟨⟨a, b, x, y, z⟩, l, r, f, e⟩
  have enough : b ≤ y + z + r := h.2
  have restore : y + z + r - (y + z + r - b) = b := by omega
  simp [JointCutoffTable.rightComplement, restore]

private theorem complement_possible (c : JointCutoffTable) (n : Nat) (h : c.Possible n) :
    n ≤ c.leftSize ∧ c.rightComplement.Possible (c.leftSize - n) := by
  rcases c with ⟨⟨a, b, l, r, t⟩, u, v, f, e⟩
  rcases h with ⟨w, ⟨x, y, i, j, z, hx, hy, hxlo, hxhi, hylo, hyhi, hzi, hzj, hshared, rfl⟩, rfl⟩
  change x ≤ l at hx
  change y ≤ r at hy
  change x + i ≤ a at hxlo
  change a ≤ x + i + u at hxhi
  change y + j ≤ b at hylo
  change b ≤ y + j + v at hyhi
  change i + j ≤ t + z at hshared
  have htj : j ≤ t := by omega
  have hrbudget : b ≤ r + t + v := by omega
  constructor
  · simp only [JointCutoffTable.leftSize]
    omega
  · refine ⟨a - x - i + (r - y) + (i - z),
            ⟨a - x - i, r - y, i, t - j, i - z, ?_⟩, ?_⟩
    · simp only [JointCutoffTable.rightComplement]
      repeat' apply And.intro
      all_goals first | trivial | omega
    · simp only [JointCutoffTable.rightComplement, JointCutoffTable.leftSize]
      omega

private theorem table_max_overlap (c : JointCutoffTable) (h : c.Enough) :
    c.Possible c.maxOverlap ∧ ∀ n, c.Possible n → n ≤ c.maxOverlap := by
  have ⟨possible, bound⟩ := joint_overlap_maximum c.capacity c.leftOutside c.rightOutside h.1 h.2
  refine ⟨⟨_, possible, rfl⟩, ?_⟩
  rintro n ⟨w, hw, rfl⟩
  exact Nat.add_le_add_left (bound w hw) _

/-- The two values returned by Julia are the tight extrema of left-list
    replacements under the complete cutoff-count model. When the two lists
    have equal size, twice these values gives discordant membership counts. -/
theorem joint_exchange_extrema (c : JointCutoffTable) (h : c.Enough) :
    let low := c.leftSize - c.maxOverlap
    let high := c.rightComplement.maxOverlap
    (∃ n, c.Possible n ∧ c.leftSize - n = low) ∧
    (∃ n, c.Possible n ∧ c.leftSize - n = high) ∧
    ∀ n, c.Possible n → low ≤ c.leftSize - n ∧ c.leftSize - n ≤ high := by
  intro low high
  have ⟨maxPossible, overlapBound⟩ := table_max_overlap c h
  have ⟨compPossible, compBound⟩ := table_max_overlap c.rightComplement (right_complement_enough c h)
  have ⟨compFits, compWitness⟩ := complement_possible c.rightComplement _ compPossible
  rw [right_complement_involution c h] at compWitness
  have sizeInvariant : c.rightComplement.leftSize = c.leftSize := by
    simp only [JointCutoffTable.rightComplement, JointCutoffTable.leftSize]
    omega
  rw [sizeInvariant] at compFits compWitness
  refine ⟨⟨_, maxPossible, rfl⟩, ⟨_, compWitness, ?_⟩, ?_⟩
  · dsimp [high]
    omega
  · intro n possible
    exact ⟨Nat.sub_le_sub_left (overlapBound n possible) _,
      compBound _ (complement_possible c n possible).2⟩

/-- The shared tie class admits every pair of sublists allowed by
    inclusion-exclusion. Pick the shared prefix, extend the first list, and
    fill the second list's remaining places beyond the entire first list. -/
theorem shared_tie_witness [DecidableEq α] (roster : List α) (i j z : Nat)
    (unique : roster.Nodup) (hzi : z ≤ i) (hzj : z ≤ j)
    (capacity : i + j ≤ roster.length + z) :
    ∃ a b : List α, a.Sublist roster ∧ b.Sublist roster ∧
      a.length = i ∧ b.length = j ∧ selectedCount (fun x => decide (x ∈ b)) a = z := by
  let a := roster.take i
  let common := roster.take z
  let tail := (roster.drop i).take (j - z)
  have hi : i ≤ roster.length := by omega
  have commonLen : common.length = z := List.length_take_of_le (by omega)
  have tailLen : tail.length = j - z := List.length_take_of_le (by simp; omega)
  have commonSub : common.Sublist a := List.take_sublist_take_left hzi
  have tailSub : tail.Sublist (roster.drop i) := List.take_sublist _ _
  have bothSub : (common ++ tail).Sublist roster := by
    have split := commonSub.append tailSub
    simpa [a] using split
  have separated : ∀ x ∈ a, x ∉ tail := by
    have split : (a ++ roster.drop i).Nodup := by simpa [a] using unique
    intro x hx ht
    exact (List.pairwise_append.mp split).2.2 x hx x (tailSub.subset ht) rfl
  have commonFilter : a.filter (fun x => decide (x ∈ common)) = common := by
    have split : common ++ (a.drop z) = a := by
      have prefixEq : a.take z = common := by simp [a, common, List.take_take, Nat.min_eq_left hzi]
      rw [← prefixEq, List.take_append_drop]
    have uniqueSplit : (common ++ a.drop z).Nodup := by
      rw [split]
      exact List.Nodup.sublist (List.take_sublist _ _) unique
    have noExtra : (a.drop z).filter (fun x => decide (x ∈ common)) = [] := by
      apply List.filter_eq_nil_iff.mpr
      intro x hx
      have neq := (List.pairwise_append.mp uniqueSplit).2.2
      have absent : x ∉ common := fun hc => neq x hc x hx rfl
      simp [absent]
    conv => lhs; arg 2; rw [← split]
    rw [List.filter_append, noExtra, List.append_nil]
    exact List.filter_eq_self.mpr (by simp)
  refine ⟨a, common ++ tail, List.take_sublist _ _, bothSub, List.length_take_of_le hi,
    by simp [commonLen, tailLen, Nat.add_sub_of_le hzj], ?_⟩
  have filt : a.filter (fun x => decide (x ∈ common ++ tail)) =
      a.filter (fun x => decide (x ∈ common)) := by
    apply List.filter_congr
    intro x hx
    simp [separated x hx]
  unfold selectedCount
  rw [filt, commonFilter]
  exact commonLen

/-- Comparing to the complement counts left-only identities, i.e. exchanges
    for two lists with the same size. This identity holds on the same roster
    even when the comparison list has another size. -/
theorem overlap_complement (p q : α → Bool) (roster : List α) :
    selectedCount (fun i => p i && !q i) roster =
      selectedCount p roster - selectedCount (fun i => p i && q i) roster := by
  induction roster with
  | nil => rfl
  | cons i rest ih =>
    have hbound : selectedCount (fun j => p j && q j) rest ≤ selectedCount p rest := by
      have hh := List.filter_sublist (p := q) (l := rest.filter p)
      simpa only [selectedCount, List.filter_filter, Bool.and_comm] using hh.length_le
    cases hp : p i <;> cases hq : q i <;> simp [selectedCount, hp, hq] at * <;> omega

/-- DRG table obtained by replay of the archived episode scores at six digits. -/
def drgCutoff : JointCutoffTable := ⟨⟨16, 1, 15, 0, 1⟩, 270, 0, 74, 0⟩

/-- ERK table obtained by replay of the archived HeLa scores at six digits. -/
def erkCutoff : JointCutoffTable := ⟨⟨1, 1, 0, 1, 0⟩, 2, 0, 33, 10⟩

example : drgCutoff.leftSize - drgCutoff.maxOverlap = 0 ∧
    drgCutoff.rightComplement.maxOverlap = 16 := by decide

example : erkCutoff.leftSize - erkCutoff.maxOverlap = 11 ∧
    erkCutoff.rightComplement.maxOverlap = 11 := by decide

#print axioms greedy_overlap_feasible
#print axioms greedy_overlap_optimal
#print axioms joint_overlap_maximum
#print axioms joint_exchange_extrema
#print axioms shared_tie_witness
#print axioms overlap_complement
end RhoDyn
