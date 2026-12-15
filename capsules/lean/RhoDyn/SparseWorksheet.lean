import Std
namespace RhoDyn

/-- Mathematical view of a sparse worksheet row. An omitted cell remains missing
    even when a later column is present. -/
def worksheetCell (column : Nat) : List (Nat × α) → Option α
  | [] => none
  | (key, value) :: cells => if key == column then some value else worksheetCell column cells

theorem worksheet_cell_missing (column : Nat) (cells : List (Nat × α)) :
    worksheetCell column cells = none ↔ column ∉ cells.map Prod.fst := by
  induction cells with
  | nil => simp [worksheetCell]
  | cons cell cells ih =>
    obtain ⟨key, value⟩ := cell
    by_cases same : key = column
    · subst key
      simp [worksheetCell]
    · have flipped : column ≠ key := Ne.symm same
      simp [worksheetCell, same, flipped, ih]

theorem worksheet_cell_preserved {cells : List (Nat × α)} {column : Nat} {value : α}
    (unique : (cells.map Prod.fst).Nodup) (present : (column, value) ∈ cells) :
    worksheetCell column cells = some value := by
  induction cells with
  | nil => simp at present
  | cons cell cells ih =>
    obtain ⟨key, sample⟩ := cell
    simp only [List.map_cons, List.nodup_cons] at unique
    rcases List.mem_cons.mp present with same | tail
    · cases same
      simp [worksheetCell]
    · have separated : key ≠ column := by
        intro same
        subst key
        exact unique.1 (List.mem_map_of_mem tail)
      simp [worksheetCell, separated, ih unique.2 tail]

#print axioms worksheet_cell_missing
#print axioms worksheet_cell_preserved

end RhoDyn
