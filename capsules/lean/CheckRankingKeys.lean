import RhoDyn.ArchivedCutoffs
import RhoDyn.Peak
import RhoDyn.Binary64
import RhoDyn.Rounding

private abbrev Identity := String × String × String × String

private structure BinaryTrace where
  low : Int
  high : Int
  times : List Int
  signals : List Int

private def checkIdentity (cohort condition replicate cell : String) : Except String Identity := do
  unless cohort == "erk" || cohort == "drg" do throw "unknown cohort"
  if condition.isEmpty || replicate.isEmpty || cell.isEmpty then throw "missing trajectory identity"
  return (cohort, condition, replicate, cell)

private def decodeWord (text : String) : Except String Int := do
  if text.length > 20 then throw "binary64 word exceeds 64 bits"
  let some word := text.toNat? | throw "invalid binary64 word"
  let some value := RhoDyn.binary64Count word | throw "nonfinite or oversize binary64 word"
  return value

private def readBinaryTrace (line : String) : Except String (Identity × BinaryTrace) := do
  let [cohort, condition, replicate, cell, lower, upper, times, signals] :=
    line.splitOn "\t" | throw "expected eight binary64 fields"
  let identity ← checkIdentity cohort condition replicate cell
  let low ← decodeWord lower
  let high ← decodeWord upper
  let times ← (times.splitOn ",").mapM decodeWord
  let signals ← (signals.splitOn ",").mapM decodeWord
  unless times.length == signals.length && times.length ≥ 2 do throw "unaligned binary64 samples"
  return (identity, ⟨low, high, times, signals⟩)

private def checkLine (source : Std.HashMap Identity BinaryTrace) (line : String) :
    Except String (Identity × Nat × RhoDyn.ArchivedScores) := do
  let [cohort, condition, replicate, cell, lower, upper, timeUnits, signalUnits, times, signals,
      numerator, denominator, peakNum, peakDen, key] :=
    line.splitOn "\t" | throw "expected fifteen tab-separated fields"
  let identity ← checkIdentity cohort condition replicate cell
  let some raw := source[identity]? | throw "trajectory missing from the frozen source"
  let some timeScale := timeUnits.toNat? | throw "invalid time scale"
  let some signalScale := signalUnits.toNat? | throw "invalid signal scale"
  if timeScale == 0 || signalScale == 0 then throw "trajectory scales must be positive"
  let some low := lower.toInt? | throw "invalid lower bound"
  let some high := upper.toInt? | throw "invalid upper bound"
  if high < low then throw "reversed window bounds"
  let some ticks := (times.splitOn ",").mapM String.toNat? | throw "invalid time tick"
  let some values := (signals.splitOn ",").mapM String.toInt? | throw "invalid signal value"
  unless ticks.length == values.length && ticks.length ≥ 2 do throw "unaligned or short trajectory"
  unless ticks.head? == some 0 do throw "trajectory must start at tick zero"
  unless ticks.zip (ticks.drop 1) |>.all (fun (t, u) => t < u) do
    throw "time ticks must strictly increase"
  let denom := RhoDyn.binary64LatticeDenominator
  unless ticks.length == raw.times.length do throw "trajectory length disagrees with frozen source"
  unless signalScale * raw.low == denom * low && signalScale * raw.high == denom * high do
    throw s!"window bounds disagree with binary64 source for {identity}"
  let some origin := raw.times.head? | throw "no source timestamps"
  unless (raw.times.zip ticks).all (fun (t, tick) => timeScale * (t - origin) == denom * tick) do
    throw s!"time lattice disagrees with binary64 source for {identity}"
  unless (raw.signals.zip values).all (fun (signal, value) => signalScale * signal == denom * value) do
    throw s!"signal lattice disagrees with binary64 source for {identity}"
  let some n := numerator.toNat? | throw "invalid numerator"
  let some d := denominator.toNat? | throw "invalid denominator"
  let some expected := key.toNat? | throw "invalid key"
  if d == 0 || n > d then throw "residence fraction outside [0, 1]"
  let samples := ticks.zip values
  let intervals := RhoDyn.intervals samples
  let total := RhoDyn.totalTime intervals
  let residence := RhoDyn.residence (RhoDyn.inWindow low high) intervals
  if total == 0 || residence * d != total * n then
    throw s!"residence fraction disagrees for {cohort}/{condition}/{replicate}/{cell}"
  let residenceKey := RhoDyn.residenceRankKey 6 low high samples
  if residenceKey != expected then
    throw s!"ranking key disagrees for {cohort}/{condition}/{replicate}/{cell}"
  let some first := raw.signals.head? | throw "no source signals"
  let peak := raw.signals.drop 1 |>.foldl max first
  let some p := peakNum.toInt? | throw "invalid peak numerator"
  let some q := peakDen.toNat? | throw "invalid peak denominator"
  if q == 0 || q * peak != denom * p then
    throw s!"peak disagrees for {cohort}/{condition}/{replicate}/{cell}"
  return (identity, ticks.length, ⟨(condition, replicate, cell), peak, residenceKey⟩)

private def readMembership (path : System.FilePath) :
    IO (Std.HashMap RhoDyn.TrajectoryIdentity (Bool × Bool)) := do
  let lines ← IO.FS.lines path
  unless lines[0]? == some "condition\treplicate\tcell_id\tpeak\tduration" do
    throw (IO.userError "invalid membership header")
  let mut expected : Std.HashMap RhoDyn.TrajectoryIdentity (Bool × Bool) := {}
  for line in lines.toList.drop 1 do
    let [condition, replicate, cell, peak, duration] := line.splitOn "\t" |
      throw (IO.userError "invalid membership row")
    let identity := (condition, replicate, cell)
    if expected.contains identity then throw (IO.userError "duplicate membership identity")
    unless (peak == "0" || peak == "1") && (duration == "0" || duration == "1") &&
      (peak == "1" || duration == "1") do throw (IO.userError "invalid membership mask")
    expected := expected.insert identity (peak == "1", duration == "1")
  return expected

private def checkCohort (fixtures : System.FilePath) (name : String)
    (roster : List RhoDyn.ArchivedScores) (frozenTable : RhoDyn.JointCutoffTable) : IO Unit := do
  let size := (roster.length + 3) / 4
  let some peak := RhoDyn.archivedCutoff (·.peak) roster size |
    throw (IO.userError "invalid peak cutoff")
  let some residence := RhoDyn.archivedCutoff (·.residence) roster size |
    throw (IO.userError "invalid residence cutoff")
  unless roster.countP peak.tied == peak.slots do
    throw (IO.userError "the fixed-peak reference requires a unique peak membership")
  let table := RhoDyn.archivedJointTable roster residence peak
  letI : Decidable table.Enough := by unfold RhoDyn.JointCutoffTable.Enough; infer_instance
  unless table == frozenTable && table.leftSize == size && decide table.Enough do
    throw (IO.userError s!"cutoff contingency disagrees for {name}")

  let expected ← readMembership (fixtures / s!"{name}-membership.tsv")
  let peakList : Std.HashSet RhoDyn.TrajectoryIdentity := Std.HashSet.ofList peak.chosen
  let residenceList : Std.HashSet RhoDyn.TrajectoryIdentity := Std.HashSet.ofList residence.chosen
  let identities : Std.HashSet RhoDyn.TrajectoryIdentity := Std.HashSet.ofList (roster.map (·.identity))
  if peakList.size != size || residenceList.size != size then
    throw (IO.userError "duplicate or missing ranked trajectories")
  for (identity, _) in expected.toList do
    unless identities.contains identity do throw (IO.userError "unknown frozen membership identity")
  for row in roster do
    let actual := (peakList.contains row.identity, residenceList.contains row.identity)
    unless actual == (expected[row.identity]?.getD (false, false)) do
      throw (IO.userError s!"shortlist membership disagrees for {name}/{row.identity}")

  let counts ← IO.FS.lines (fixtures / s!"{name}-discordance.tsv")
  let some row := counts[1]? | throw (IO.userError "missing discordance row")
  let some [deterministic, lower, upper] := (row.splitOn "\t").mapM String.toNat? |
    throw (IO.userError "invalid discordance row")
  let isPeak := fun (x : RhoDyn.ArchivedScores) => peakList.contains x.identity
  let isResidence := fun (x : RhoDyn.ArchivedScores) => residenceList.contains x.identity
  unless RhoDyn.cutoffMaskValid roster peak.classify isPeak peak.slots &&
      RhoDyn.cutoffMaskValid roster residence.classify isResidence residence.slots do
    throw (IO.userError s!"deterministic list violates the cutoff for {name}")
  let differences := roster.countP (fun x => isPeak x != isResidence x)
  let minDifferences := 2 * (table.leftSize - table.maxOverlap)
  let maxDifferences := 2 * table.rightComplement.maxOverlap
  unless (differences, minDifferences, maxDifferences) == (deterministic, lower, upper) do
    throw (IO.userError s!"discordance bounds disagree for {name}")
  for (favorOverlap, target) in [(true, minDifferences), (false, maxDifferences)] do
    let witness := RhoDyn.archivedResidenceWitness roster residence isPeak favorOverlap
    let members : Std.HashSet RhoDyn.TrajectoryIdentity := Std.HashSet.ofList witness
    let selected := fun (x : RhoDyn.ArchivedScores) => members.contains x.identity
    unless members.size == size && RhoDyn.cutoffMaskValid roster residence.classify selected residence.slots do
      throw (IO.userError s!"endpoint witness violates the cutoff for {name}")
    unless roster.countP (fun x => isPeak x != selected x) == target do
      throw (IO.userError s!"endpoint witness does not attain the requested bound for {name}")

  IO.println s!"{name}: {size} trajectories in each shortlist, {differences} differences, admissible {minDifferences}–{maxDifferences}, both endpoints witnessed"

/-- Check the exact residence rounding on both complete frozen cohorts. -/
def main (args : List String) : IO Unit := do
  let [reference, path, fixtures] := args |
    throw (IO.userError "usage: CheckRankingKeys BINARY64_INPUT JULIA_KEYS FIXTURES")
  let mut source : Std.HashMap Identity BinaryTrace := {}
  let lines ← IO.FS.lines reference
  unless lines[0]? == some "cohort\tcondition\treplicate\tcell_id\tlow\thigh\ttimes\tsignals" do
    throw (IO.userError "invalid binary64 reference header")
  for line in lines.toList.drop 1 do
    let (identity, trace) ← IO.ofExcept (readBinaryTrace line)
    if source.contains identity then throw (IO.userError "duplicate binary64 trajectory identity")
    source := source.insert identity trace
  let mut seen : Std.HashSet Identity := {}
  let mut erk := []
  let mut drg := []
  let mut points := 0
  for line in ← IO.FS.lines path do
    let (row, count, scores) ← IO.ofExcept (checkLine source line)
    if seen.contains row then throw (IO.userError "duplicate trajectory identity")
    seen := seen.insert row
    if row.1 == "erk" then erk := scores :: erk else drg := scores :: drg
    points := points + count
  unless erk.length == 180 && drg.length == 360 && source.size == seen.size do
    throw (IO.userError s!"unexpected cohort sizes: ERK {erk.length}, DRG {drg.length}, source {source.size}")
  IO.println s!"Exact binary64 lattice agrees at {points} sample pairs"
  IO.println s!"Exact residence fractions and ranking keys agree for ERK {erk.length} and DRG {drg.length} trajectories"
  checkCohort fixtures "erk" erk RhoDyn.erkCutoff
  checkCohort fixtures "drg" drg RhoDyn.drgCutoff
