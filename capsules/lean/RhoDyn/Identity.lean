import Std
namespace RhoDyn

abbrev TraceKey := String × String × String

/-- Select rows matching condition, replicate, and cell identity. -/
def traceRows (key : α → TraceKey) (rows : List α) (wanted : TraceKey) : List α :=
  rows.filter (fun row => decide (key row = wanted))

theorem trace_membership (key : α → TraceKey) (rows : List α) (wanted : TraceKey)
    (le : α → α → Bool) (row : α) :
    row ∈ (traceRows key rows wanted).mergeSort le ↔ row ∈ rows ∧ key row = wanted := by
  simp [traceRows]

theorem trace_groups_disjoint (key : α → TraceKey) (rows : List α) (a b : TraceKey)
    (row : α) (ha : row ∈ traceRows key rows a) (hb : row ∈ traceRows key rows b) :
    a = b := by
  simp [traceRows] at ha hb
  exact ha.2.symm.trans hb.2

/-- Sorting this group and retaining its complement preserves every input
    occurrence, including repetitions of the same observation. -/
theorem trace_partition_permutation (key : α → TraceKey) (rows : List α)
    (wanted : TraceKey) (le : α → α → Bool) :
    ((traceRows key rows wanted).mergeSort le ++
       rows.filter (fun r => !decide (key r = wanted))).Perm rows := by
  exact ((List.mergeSort_perm _ _).append_right _).trans (List.filter_append_perm _ _)

theorem trace_append (key : α → TraceKey) (a b : List α) (wanted : TraceKey) :
    traceRows key (a ++ b) wanted = traceRows key a wanted ++ traceRows key b wanted := by
  simp [traceRows, List.filter_append]

/-- Each matching row is retained with the multiplicity it had in the input. -/
theorem trace_count_of_matching_key [DecidableEq α] (key : α → TraceKey)
    (rows : List α) (wanted : TraceKey) (le : α → α → Bool) (row : α)
    (sameKey : key row = wanted) :
    ((traceRows key rows wanted).mergeSort le).count row = rows.count row := by
  rw [(List.mergeSort_perm _ _).count_eq row]
  unfold traceRows
  exact List.count_filter (by simp [sameKey])

#print axioms trace_count_of_matching_key
#print axioms trace_membership
#print axioms trace_groups_disjoint
#print axioms trace_partition_permutation
#print axioms trace_append
end RhoDyn
