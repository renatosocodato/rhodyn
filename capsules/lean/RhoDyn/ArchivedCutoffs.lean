import RhoDyn.JointCutoff
import RhoDyn.RankStability
namespace RhoDyn

abbrev TrajectoryIdentity := String × String × String

structure ArchivedScores where
  identity : TrajectoryIdentity
  peak : Int
  residence : Int

private def identityOrder (key : TrajectoryIdentity) : String × String × String :=
  (key.1, key.2.2, key.2.1)

/-- Descending score, then condition, cell and replicate. -/
def rankArchived (score : ArchivedScores → Int) (roster : List ArchivedScores) : List ArchivedScores :=
  roster.mergeSort fun a b =>
    if score a == score b then compare (identityOrder a.identity) (identityOrder b.identity) != .gt
    else score a > score b

structure ArchivedCutoff where
  value : Int
  fixed : ArchivedScores → Bool
  tied : ArchivedScores → Bool
  slots : Nat
  chosen : List TrajectoryIdentity

def ArchivedCutoff.excluded (cutoff : ArchivedCutoff) (x : ArchivedScores) : Bool :=
  !(cutoff.fixed x || cutoff.tied x)

def archivedCutoff (score : ArchivedScores → Int) (roster : List ArchivedScores) (size : Nat) :
    Option ArchivedCutoff := do
  if size == 0 then none else
    let ranked := rankArchived score roster
    let atCut ← ranked[size - 1]?
    let value := score atCut
    let fixed := fun x => decide (value < score x)
    let tied := fun x => decide (score x = value)
    letI : Decidable (CutoffContainsRank roster score value size) := by
      unfold CutoffContainsRank selectedCount
      infer_instance
    if CutoffContainsRank roster score value size then
      some ⟨value, fixed, tied, size - roster.countP fixed, (ranked.take size).map ArchivedScores.identity⟩
    else none

/-- An accepted runtime cutoff has the requested rank in its tie class. -/
theorem archived_cutoff_has_rank (score : ArchivedScores → Int) (roster : List ArchivedScores)
    (size : Nat) (cutoff : ArchivedCutoff)
    (found : archivedCutoff score roster size = some cutoff) :
    CutoffContainsRank roster score cutoff.value size := by
  unfold archivedCutoff at found
  split at found
  · contradiction
  · cases h : (rankArchived score roster)[size - 1]? with
    | none => simp [h] at found
    | some row =>
      simp only [h, bind, Option.bind] at found
      split at found
      · cases found
        assumption
      · contradiction

/-- Count intersections on the paired roster, so observations cannot be
    paired by rank or by their input positions in separate lists. -/
def archivedJointTable (roster : List ArchivedScores) (left right : ArchivedCutoff) : JointCutoffTable :=
  let both := fun p q => roster.countP (fun x => p x && q x)
  ⟨⟨left.slots, right.slots, both left.tied right.fixed, both left.fixed right.tied, both left.tied right.tied⟩,
    both left.tied right.excluded, both left.excluded right.tied, both left.fixed right.fixed,
    both left.fixed right.excluded⟩

#print axioms archived_cutoff_has_rank
end RhoDyn
