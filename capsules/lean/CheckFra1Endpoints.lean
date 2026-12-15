import RhoDyn.ArchivedCutoffs
import RhoDyn.Binary64
import RhoDyn.Endpoint

open RhoDyn

private abbrev Well := String × String × String

private structure CellOutcome where
  identity : TrajectoryIdentity
  duration : Int
  area : Int
  peak : Int
  fra1 : Int

private def wordValue (word : String) : Except String Int := do
  let some bits := word.toNat? | throw "invalid binary64 word"
  let some value := binary64Count bits | throw "nonfinite or oversize binary64 word"
  return value

private def parseCell (line : String) : Except String (Well × CellOutcome) := do
  let [plate, well, treatment, row, duration, area, peak, fra1] := line.splitOn "\t" |
    throw "invalid paired cell row"
  let some id := row.toNat? | throw "invalid spreadsheet row"
  unless id ≥ 1 && id ≤ 71459 do throw "spreadsheet row outside the source range"
  let some duration := duration.toNat? | throw "invalid residence key"
  let some area := area.toInt? | throw "invalid area key"
  let peak ← wordValue peak
  let fra1 ← wordValue fra1
  let paddedId := String.mk (List.replicate (5 - row.length) '0') ++ row
  return ((plate, well, treatment), ⟨(plate, well, paddedId), duration, area, peak, fra1⟩)

/-- Compare a standardized endpoint contrast without approximating its
    positive square root. Branch on sign before comparing squared values. -/
private def standardizedLE (delta factor denominator : Int) (bound q : Int) : Bool :=
  if delta < 0 && bound ≥ 0 then true
  else if delta ≥ 0 && bound < 0 then false
  else
    let leftSq := (delta * q)^2 * factor
    let rightSq := bound^2 * denominator
    if delta < 0 then rightSq ≤ leftSq else leftSq ≤ rightSq

#guard standardizedLE 2 2 4 142 100
#guard !standardizedLE 2 2 4 140 100
#guard standardizedLE (-2) 2 4 (-140) 100
#guard !standardizedLE (-2) 2 4 (-142) 100

private def matchesPrinted (delta factor denominator printed : Int) : Bool :=
  let accuracy := 10 ^ 10
  let center := printed * accuracy
  let unit := binary64LatticeDenominator
  let q := unit * accuracy
  standardizedLE delta factor denominator (center + unit) q &&
    standardizedLE (-delta) factor denominator (unit - center) q

private def endpointBounds (roster : List ArchivedScores) (cutoff : ArchivedCutoff)
    (outcome : ArchivedScores → Int) : Int × Int :=
  let sumFixed := ((roster.filter cutoff.fixed).map outcome).sum
  endpointSumBounds sumFixed ((roster.filter cutoff.tied).map outcome) cutoff.slots

private def verifyWell (key : Well) (reference : String) (rows : List CellOutcome)
    (expected : List Nat) (printed : List Int) : IO Unit := do
  unless reference == "peak" || reference == "normalised area" do
    throw (IO.userError "unknown Fra-1 reference score")
  let roster := rows.map fun row =>
    ⟨row.identity, if reference == "peak" then row.peak else row.area, row.duration⟩
  let endpoints : Std.HashMap TrajectoryIdentity Int := Std.HashMap.ofList (rows.map fun row => (row.identity, row.fra1))
  let outcome := fun row : ArchivedScores => endpoints[row.identity]?.getD 0
  let n := roster.length
  let size := (n + 3) / 4
  let some duration := archivedCutoff (·.residence) roster size | throw (IO.userError "invalid residence cutoff")
  let some ref := archivedCutoff (·.peak) roster size | throw (IO.userError "invalid reference cutoff")
  let table := archivedJointTable roster duration ref
  letI : Decidable table.Enough := by unfold JointCutoffTable.Enough; infer_instance
  let actual := [n, size, roster.countP duration.tied, duration.slots, roster.countP ref.tied, ref.slots,
    table.leftSize - table.maxOverlap, table.rightComplement.maxOverlap]
  unless actual == expected && table.leftSize == size && decide table.Enough do
    throw (IO.userError s!"Fra-1 cutoff counts disagree for {key}/{reference}")
  let durationSet : Std.HashSet TrajectoryIdentity := Std.HashSet.ofList duration.chosen
  let refSet : Std.HashSet TrajectoryIdentity := Std.HashSet.ofList ref.chosen
  let inDuration := fun (row : ArchivedScores) => durationSet.contains row.identity
  let inReference := fun (row : ArchivedScores) => refSet.contains row.identity
  unless durationSet.size == size && refSet.size == size &&
      cutoffMaskValid roster duration.classify inDuration duration.slots &&
      cutoffMaskValid roster ref.classify inReference ref.slots do
    throw (IO.userError s!"Fra-1 deterministic shortlist violates cutoff for {key}/{reference}")
  let selectedSum := fun (pick : ArchivedScores → Bool) => ((roster.filter pick).map outcome).sum
  let a := endpointBounds roster duration outcome
  let b := endpointBounds roster ref outcome
  let differences := [selectedSum inDuration - selectedSum inReference, a.1 - b.2, a.2 - b.1]
  let values := rows.map (·.fra1)
  let varianceNumerator := Int.ofNat n * (values.map fun x => x^2).sum - values.sum^2
  let sampleFactor : Int := n * (n - 1)
  let denominator := (Int.ofNat size)^2 * varianceNumerator
  unless varianceNumerator > 0 && printed.length == differences.length &&
      (differences.zip printed).all (fun (delta, target) => matchesPrinted delta sampleFactor denominator target) do
    throw (IO.userError s!"Fra-1 endpoint contrast disagrees for {key}/{reference}")

def main (args : List String) : IO Unit := do
  let [cells, expected] := args | throw (IO.userError "usage: CheckFra1Endpoints JULIA_CELLS REFERENCE")
  let lines ← IO.FS.lines cells
  unless lines[0]? == some "plate\twell\ttreatment\trow\tresidence\tarea_key\tpeak_word\tfra1_word" do
    throw (IO.userError "invalid Fra-1 score header")
  let mut groups : Std.HashMap Well (List CellOutcome) := {}
  let mut seenCells : Std.HashSet String := {}
  for line in lines.toList.drop 1 do
    let (key, row) ← IO.ofExcept (parseCell line)
    if seenCells.contains row.identity.2.2 then throw (IO.userError "duplicate paired spreadsheet row")
    seenCells := seenCells.insert row.identity.2.2
    groups := groups.insert key (row :: groups[key]?.getD [])
  unless groups.size == 242 && seenCells.size == 53542 do
    throw (IO.userError "incomplete Fra-1 ranked roster")
  let references ← IO.FS.lines expected
  unless references[0]? == some "plate\twell\tcondition\treference\tpaired_cells\tshortlist_size\tresidence_tie_count\tresidence_slots_from_tie\treference_tie_count\treference_slots_from_tie\tminimum_exchanges\tmaximum_exchanges\tdifference_word\tdifference_low_word\tdifference_high_word" do
    throw (IO.userError "invalid Fra-1 reference header")
  let mut checked : Std.HashSet (Well × String) := {}
  for line in references.toList.drop 1 do
    let plate :: well :: treatment :: reference :: fields := line.splitOn "\t" |
      throw (IO.userError "invalid Fra-1 reference row")
    let key := (plate, well, treatment)
    let some roster := groups[key]? | throw (IO.userError "missing Fra-1 well")
    let some counts := (fields.take 8).mapM String.toNat? | throw (IO.userError "invalid Fra-1 reference count")
    let printed ← IO.ofExcept ((fields.drop 8).mapM wordValue)
    if checked.contains (key, reference) then throw (IO.userError "duplicate Fra-1 reference contrast")
    verifyWell key reference roster counts printed
    checked := checked.insert (key, reference)
  unless checked.size == 484 do throw (IO.userError "incomplete Fra-1 reference rows")
  IO.println s!"Fra-1: exact endpoint and exchange bounds agree for {checked.size} well–reference contrasts"
