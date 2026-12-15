import RhoDyn.ArchivedCutoffs
import RhoDyn.Trapezoid

open RhoDyn

private structure CellTrace where
  identity : TrajectoryIdentity
  samples : List (Nat × Int)

private structure RecordingReference where
  ligand : String
  experiment : String
  original : Bool
  start : Nat
  cells : Nat
  places : Nat
  peak : Nat × Nat
  area : Nat × Nat
  terminal : Option (List Nat)

private def frames : List Nat := (List.range 24).map fun i => 5 + 7 * i

private def parseTrace (line : String) : Except String ((String × String) × CellTrace) := do
  let [ligand, experiment, cell, ts, ys] := line.splitOn "\t" | throw "invalid trace row"
  let some times := (ts.splitOn ",").mapM String.toNat? | throw "invalid half-minute tick"
  let some signals := (ys.splitOn ",").mapM String.toInt? | throw "invalid reporter unit"
  unless times == frames && signals.length == times.length && !cell.isEmpty do
    throw s!"trace outside the complete recording grid: {experiment}/{cell}"
  return ((ligand, experiment), ⟨(ligand, experiment, cell), times.zip signals⟩)

private def parseReference (line : String) : Except String RecordingReference := do
  let [ligand, experiment, original, first, cells, places, peakLo, peakHi, areaLo, areaHi,
      terminalArea, terminalLo, terminalHi, terminalTies, terminalSlots] :=
    line.splitOn "\t" | throw "invalid recording reference row"
  unless original == "TRUE" || original == "FALSE" do throw "invalid recording class"
  let some [start, n, k, pLo, pHi, aLo, aHi] :=
    [first, cells, places, peakLo, peakHi, areaLo, areaHi].mapM String.toNat? |
      throw "invalid recording bounds"
  unless (start == 1 || start == 8) && n > 0 && k == (n + 3) / 4 && pLo ≤ pHi && aLo ≤ aHi do
    throw "invalid recording window, cohort size or bounds"
  let terminalFields := [terminalArea, terminalLo, terminalHi, terminalTies, terminalSlots]
  let terminal := terminalFields.mapM String.toNat?
  if terminal.isNone && terminalFields != ["-", "-", "-", "-", "-"] then
    throw "invalid terminal reference"
  unless terminal.isSome == (original == "FALSE" && start == 1) do
    throw "wrong recording or window for terminal reference"
  return ⟨ligand, experiment, original == "TRUE", start, n, k, (pLo, pHi), (aLo, aHi), terminal⟩

private def score (trace : CellTrace) (start : Nat) (excludeTerminal : Bool)
    (useArea : Bool) : Option ArchivedScores := do
  let retained := trace.samples.drop start
  let points := if excludeTerminal then retained.dropLast else retained
  let first ← points.head?
  let terms := trapezoidTerms points
  if terms.isEmpty then none else
    let peak := points.tail.foldl (fun p sample => max p sample.2) first.2
    let reference := if useArea then trapezoidHeight terms else peak
    let residence := residenceRankKey 6 7623 10000000000000000 points
    some ⟨trace.identity, reference, residence⟩

private def requireUniqueReference (roster : List ArchivedScores) (size : Nat) :
    IO (ArchivedCutoff × ArchivedCutoff × Std.HashSet TrajectoryIdentity) := do
  let some reference := archivedCutoff (·.peak) roster size | throw (IO.userError "reference cutoff missing")
  let some duration := archivedCutoff (·.residence) roster size | throw (IO.userError "residence cutoff missing")
  unless reference.slots == roster.countP reference.tied do
    throw (IO.userError "reference tie straddles the cutoff")
  let referenceSet : Std.HashSet TrajectoryIdentity := Std.HashSet.ofList reference.chosen
  unless referenceSet.size == size &&
      cutoffMaskValid roster reference.classify (fun x => referenceSet.contains x.identity) reference.slots do
    throw (IO.userError "reference membership violates the cutoff")
  return (reference, duration, referenceSet)

private def auditCounts (name : String) (roster : List ArchivedScores) (size : Nat)
    (expected : Nat × Nat) : IO Unit := do
  let (reference, duration, referenceSet) ← requireUniqueReference roster size
  let table := archivedJointTable roster duration reference
  let minimum := table.leftSize - table.maxOverlap
  let maximum := table.rightComplement.maxOverlap
  letI : Decidable table.Enough := by unfold JointCutoffTable.Enough; infer_instance
  unless table.leftSize == size && decide table.Enough && (minimum, maximum) == expected do
    throw (IO.userError s!"exchange bounds disagree for {name}: {minimum}–{maximum}")
  let inReference := fun (x : ArchivedScores) => referenceSet.contains x.identity
  let fixedMatches := roster.countP (fun x => duration.fixed x && inReference x)
  for offset in List.range (maximum + 1 - minimum) do
    let exchanges := minimum + offset
    let witness := archivedWitnessWithTiedMatches roster duration inReference (size - exchanges - fixedMatches)
    let selected : Std.HashSet TrajectoryIdentity := Std.HashSet.ofList witness
    let inWitness := fun (x : ArchivedScores) => selected.contains x.identity
    unless selected.size == size && cutoffMaskValid roster duration.classify inWitness duration.slots &&
        roster.countP (fun x => inWitness x && !inReference x) == exchanges do
      throw (IO.userError s!"no valid witness for {name} with {exchanges} exchanges")
  IO.println s!"{name}: {minimum}–{maximum} exchanges, every count witnessed"

private def auditTerminal (reference : RecordingReference) (traces : List CellTrace)
    (expected : List Nat) : IO Unit := do
  let some roster := traces.mapM (fun x => score x 0 true true) |
    throw (IO.userError "could not score the 2.5–79.5 min window")
  let (_area, duration, areaSet) ← requireUniqueReference roster reference.places
  let highAt83 : Std.HashSet TrajectoryIdentity := Std.HashSet.ofList
    ((traces.filter fun t => t.samples.getLast?.any fun p => p.2 ≥ 7623).map (·.identity))
  let terminalHigh := fun (x : ArchivedScores) => highAt83.contains x.identity
  let areaHigh := roster.countP (fun x => areaSet.contains x.identity && terminalHigh x)
  let fixedHigh := roster.countP (fun x => duration.fixed x && terminalHigh x)
  let tiedHigh := roster.countP (fun x => duration.tied x && terminalHigh x)
  let tied := roster.countP duration.tied
  let minimum := fixedHigh + (duration.slots - (tied - tiedHigh))
  let maximum := fixedHigh + min duration.slots tiedHigh
  unless [areaHigh, minimum, maximum, tied, duration.slots] == expected do
    throw (IO.userError s!"83 min endpoint counts disagree for {reference.experiment}")
  for (favorHigh, target) in [(false, minimum), (true, maximum)] do
    let witness := archivedResidenceWitness roster duration terminalHigh favorHigh
    let selected : Std.HashSet TrajectoryIdentity := Std.HashSet.ofList witness
    let inWitness := fun (x : ArchivedScores) => selected.contains x.identity
    unless selected.size == reference.places && cutoffMaskValid roster duration.classify inWitness duration.slots &&
        roster.countP (fun x => inWitness x && terminalHigh x) == target do
      throw (IO.userError s!"83 min endpoint witness disagrees for {reference.experiment}")
  IO.println s!"{reference.experiment} at 83 min: area {areaHigh}, residence {minimum}–{maximum}"

def main (args : List String) : IO Unit := do
  let [tracePath, referencePath] := args |
    throw (IO.userError "usage: CheckERKRecordings TRACES REFERENCE")
  let mut groups : Std.HashMap (String × String) (List CellTrace) := {}
  let mut identities : Std.HashSet TrajectoryIdentity := {}
  let traces ← IO.FS.lines tracePath
  unless traces[0]? == some "ligand\texperiment\tcell\ttime_half_minutes\tsignal_1e4" do
    throw (IO.userError "invalid trace header")
  for line in traces.toList.drop 1 do
    let (group, trace) ← IO.ofExcept (parseTrace line)
    if identities.contains trace.identity then throw (IO.userError "duplicate recording identity")
    identities := identities.insert trace.identity
    groups := groups.insert group (trace :: groups[group]?.getD [])
  let records ← IO.FS.lines referencePath
  unless records[0]? == some "ligand\texperiment\toriginal\tfirst_frame\tcells\tplaces\tpeak_min\tpeak_max\tarea_min\tarea_max\tterminal_area\tterminal_low\tterminal_high\tterminal_tied\tterminal_slots" do
    throw (IO.userError "invalid recording reference header")
  let mut seen : Std.HashSet (String × String × Nat) := {}
  for line in records.toList.drop 1 do
    let r ← IO.ofExcept (parseReference line)
    let key := (r.ligand, r.experiment, r.start)
    if seen.contains key then throw (IO.userError "duplicate reference window")
    seen := seen.insert key
    let some cohort := groups[(r.ligand, r.experiment)]? | throw (IO.userError "missing recording")
    unless cohort.length == r.cells && r.original == (r.cells == 60) do
      throw (IO.userError s!"incorrect cohort size for {r.experiment}")
    for (useArea, expected) in [(false, r.peak), (true, r.area)] do
      let some roster := cohort.mapM (fun x => score x (r.start - 1) false useArea) |
        throw (IO.userError "could not rank recording")
      let label := if useArea then "area" else "peak"
      auditCounts s!"{r.ligand} {r.experiment}, frame {r.start}, {label}" roster r.places expected
    if let some expected := r.terminal then auditTerminal r cohort expected
  unless groups.size == 8 && seen.size == 16 do throw (IO.userError "incomplete recording replay")
