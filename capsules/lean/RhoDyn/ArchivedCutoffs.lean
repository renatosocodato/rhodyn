import RhoDyn.JointMembership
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

def ArchivedCutoff.classify (cutoff : ArchivedCutoff) (x : ArchivedScores) : CutoffClass :=
  if cutoff.fixed x then .fixed else if cutoff.tied x then .tied else .excluded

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
  rosterJointCutoff roster left.classify right.classify left.slots right.slots

/-- For a fixed peak list, fill the tied residence places with matching
    identities first (minimum difference) or nonmatching identities first. -/
def archivedResidenceWitness (roster : List ArchivedScores) (residence : ArchivedCutoff)
    (peakMember : ArchivedScores → Bool) (favorOverlap : Bool) : List TrajectoryIdentity :=
  let fixed := roster.filter residence.fixed
  let rankedTies := (rankArchived (·.residence) roster).filter residence.tied
  let preferred := fun x => peakMember x == favorOverlap
  let optional := (rankedTies.filter preferred ++ rankedTies.filter (fun x => !preferred x)).take residence.slots
  (fixed ++ optional).map (·.identity)

/-- Realise a requested number of reference matches among the tied places.
    Validate the returned mask and overlap when using an untrusted request. -/
def archivedWitnessWithTiedMatches (roster : List ArchivedScores) (cutoff : ArchivedCutoff)
    (reference : ArchivedScores → Bool) (targetMatches : Nat) : List TrajectoryIdentity :=
  let fixed := roster.filter cutoff.fixed
  let rankedTies := (rankArchived (·.residence) roster).filter cutoff.tied
  let agreeing := (rankedTies.filter reference).take targetMatches
  let other := (rankedTies.filter fun x => !reference x).take (cutoff.slots - targetMatches)
  (fixed ++ agreeing ++ other).map (·.identity)

#print axioms archived_cutoff_has_rank
end RhoDyn
