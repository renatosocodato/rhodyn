import RhoDyn.ArchivedCutoffs
import RhoDyn.IndexedResidence

open RhoDyn

private structure GridRow where
  tick : Nat
  valid : Bool
  signals : List (Option Nat)

private structure Scores where
  roster : List ArchivedScores
  scale : Nat
  total : Nat

private def numeric (field : String) : Except String Nat :=
  match field.toNat? with
  | some value => .ok value
  | none => .error s!"invalid unsigned integer: {field}"

private def parseSource (line : String) : Except String GridRow := do
  let time :: flag :: signals := line.splitOn "\t" | throw "invalid RhoA source row"
  let some time := time.toInt? | throw "invalid half-minute index"
  unless -10 ≤ time && time ≤ 90 && (flag == "0" || flag == "1") && signals.length == 20 do
    throw "invalid RhoA grid or roster width"
  let values ← signals.mapM fun value => if value == "_" then pure none else some <$> numeric value
  let valid := flag == "1" && values.all (fun value => value.any (· > 0))
  return ⟨(time + 10).toNat, valid, values⟩

private def checkedRows (file : System.FilePath) (header : String) : IO (List (List String)) := do
  let lines ← IO.FS.lines file
  unless lines[0]? == some header do throw (IO.userError s!"unexpected header in {file}")
  return (lines.toList.drop 1).map (·.splitOn "\t")

private def samplesFor (rows : List GridRow) (cell : Nat) : Except String (List (Nat × Nat)) :=
  rows.mapM fun row => do
    let some (some value) := row.signals[cell]? | throw "missing retained signal"
    return (row.tick, value)

private def scoreCase (baseline rows : List GridRow) (threshold : Nat) (bridge : Bool) : Except String Scores := do
  let cells := List.range 20
  let baselines ← cells.mapM fun i => do
    let values ← samplesFor baseline i
    return (values.map Prod.snd).sum
  unless baseline.length == 10 && baselines.all (· > 0) do throw "invalid normalization baseline"
  let scale := baselines.foldl (· * ·) 1
  let roster ← (cells.zip baselines).mapM fun (cell, base) => do
    let points ← samplesFor rows cell
    let some first := points.head? | throw "empty retained trace"
    unless scale % base == 0 do throw "inexact peak scale"
    let intervals := indexedIntervals bridge (points.map fun (tick, value) => (tick, Int.ofNat value))
    let duration := residence (fun raw => decide ((threshold * base : Nat) ≤ 400 * raw)) intervals
    let peak := points.tail.foldl (fun current point => max current point.2) first.2
    return ⟨("RhoA", "", toString (cell + 1)), 10 * peak * (scale / base), duration⟩
  let total := totalTime (indexedIntervals bridge (rows.map fun row => (row.tick, 0)))
  return ⟨roster, scale, total⟩

private def combinations (n : Nat) (roster : List α) : List (List α) :=
  match n, roster with
  | 0, _ => [[]]
  | _ + 1, [] => []
  | k + 1, a :: tail => (combinations k tail).map (a :: ·) ++ combinations (k + 1) tail

private def ways (cutoff : ArchivedCutoff) (roster : List ArchivedScores) : Nat :=
  (combinations cutoff.slots (roster.filter cutoff.tied)).length

private def caseCutoffs (scores : Scores) : IO (ArchivedCutoff × ArchivedCutoff) := do
  let some peak := archivedCutoff (·.peak) scores.roster 5 | throw (IO.userError "missing peak cutoff")
  let some duration := archivedCutoff (·.residence) scores.roster 5 | throw (IO.userError "missing residence cutoff")
  return (peak, duration)

private def checkSummary (scores : Scores) (values : List Nat) : IO Unit := do
  let (peak, duration) ← caseCutoffs scores
  let table := archivedJointTable scores.roster duration peak
  letI : Decidable table.Enough := by unfold JointCutoffTable.Enough; infer_instance
  let actual := [scores.total, scores.roster.countP (fun x => x.residence > 0),
    table.leftSize - table.maxOverlap, table.rightComplement.maxOverlap,
    ways peak scores.roster, ways duration scores.roster]
  unless decide table.Enough && table.leftSize == 5 && actual == values do
    throw (IO.userError s!"RhoA threshold summary disagrees: {actual} versus {values}")

private def checkTrace (scores : Scores) (cell expectedPeak expectedDuration : Nat) : IO Unit := do
  unless 1 ≤ cell && cell ≤ 20 do throw (IO.userError "invalid trace number")
  let some row := scores.roster[cell - 1]? | throw (IO.userError "missing trace")
  let difference := (row.peak * 10000000000000000 - (expectedPeak * scores.scale : Nat)).natAbs
  unless row.residence == Int.ofNat expectedDuration && difference ≤ 100 * scores.scale do
    throw (IO.userError s!"trace-level RhoA score disagrees for {cell}")

private def peakFeasible (scores : Scores) (radius : Nat) (selection : List ArchivedScores) : Bool :=
  let ids : Std.HashSet TrajectoryIdentity := Std.HashSet.ofList (selection.map (·.identity))
  let selected := fun row : ArchivedScores => ids.contains row.identity
  let lower := fun row : ArchivedScores => row.peak * 2000 - (radius * scores.scale : Nat)
  let upper := fun row : ArchivedScores => row.peak * 2000 + (radius * scores.scale : Nat)
  intervalCutoffCheck scores.roster selected lower upper

private def checkSensitivity (scores : Scores) (values : List Nat) : IO Unit := do
  let [radius, gap, peakLists, durationLists, lower, upper] := values |
    throw (IO.userError "invalid RhoA sensitivity row")
  let (peak, duration) ← caseCutoffs scores
  let ranked := rankArchived (·.peak) scores.roster
  let some after := ranked[5]? | throw (IO.userError "missing excluded peak")
  let discrepancy := ((peak.value - after.peak) * 1000000000000000000 - (gap * scores.scale : Nat)).natAbs
  unless discrepancy ≤ 10000 * scores.scale do throw (IO.userError "peak cutoff gap disagrees")
  let feasible := (combinations 5 scores.roster).filter (peakFeasible scores radius)
  let identities := feasible.map fun group => group.map (fun x => x.identity.2.2)
  unless feasible.length == peakLists && ways duration scores.roster == durationLists &&
      identities == [["11", "12", "13", "19", "20"], ["11", "12", "14", "19", "20"]] do
    throw (IO.userError "perturbed peak memberships disagree")
  let ranges := feasible.map fun group =>
    let ids : Std.HashSet TrajectoryIdentity := Std.HashSet.ofList (group.map (·.identity))
    let fixed := fun row : ArchivedScores => ids.contains row.identity
    let perturbation : ArchivedCutoff := ⟨0, fixed, fun _ => false, 0, group.map (·.identity)⟩
    let t := archivedJointTable scores.roster duration perturbation
    (t.leftSize - t.maxOverlap, t.rightComplement.maxOverlap)
  unless (ranges.map Prod.fst).min? == some lower && (ranges.map Prod.snd).max? == some upper do
    throw (IO.userError "perturbed exchange bounds disagree")
  IO.println s!"peak perturbation: {peakLists} lists, {lower}–{upper} exchanges"

def main (args : List String) : IO Unit := do
  let [path] := args | throw (IO.userError "usage: CheckRhoA FIXTURES")
  let root : System.FilePath := path
  let source ← IO.FS.lines (root / "rhoa-source.tsv")
  let header := String.intercalate "\t" (["tick", "valid"] ++ (List.range 20).map (fun i => toString (i + 1)))
  unless source[0]? == some header do throw (IO.userError "invalid RhoA source header")
  let rows ← IO.ofExcept ((source.toList.drop 1).mapM parseSource)
  unless rows.map (·.tick) == List.range 101 do throw (IO.userError "RhoA source grid is incomplete")
  let baseline := rows.take 10
  unless baseline.all (·.valid) && rows[10]?.any (·.valid) do throw (IO.userError "invalid baseline or time zero")
  let postzero := rows.drop 10
  let primary := postzero.takeWhile (·.valid)
  let common := postzero.filter (·.valid)
  unless (postzero.filter (fun row => !row.valid)).map (·.tick) == [32, 44, 73, 78, 86, 99, 100] &&
      primary.length == 22 do throw (IO.userError "RhoA missing-frame mask disagrees")

  let cases ← checkedRows (root / "rhoa-cases.tsv")
    "window\tthreshold_40\ttotal_ticks\tpositive\tmin_exchange\tmax_exchange\tpeak_lists\tresidence_lists"
  let mut checked : Std.HashMap (String × Nat) Scores := {}
  for row in cases do
    let name :: text :: fields := row | throw (IO.userError "invalid RhoA threshold row")
    let threshold ← IO.ofExcept (numeric text)
    let values ← IO.ofExcept (fields.mapM numeric)
    unless 40 ≤ threshold && threshold ≤ 44 && !checked.contains (name, threshold) do
      throw (IO.userError "unknown or duplicate RhoA threshold")
    let (window, bridge) ←
      if name == "primary" then pure (primary, false)
      else if name == "common_intervals" then pure (common, false)
      else if name == "forward_hold_across_gaps" then pure (common, true)
      else throw (IO.userError "unknown RhoA window")
    let scores ← IO.ofExcept (scoreCase baseline window threshold bridge)
    checkSummary scores values
    checked := checked.insert (name, threshold) scores
  unless checked.size == 15 do throw (IO.userError "incomplete RhoA threshold replay")

  let observed ← checkedRows (root / "rhoa-scores.tsv") "window\tthreshold_40\ttrace\tpeak_1e16\tresidence_ticks"
  let mut seen : Std.HashSet (String × Nat × Nat) := {}
  for row in observed do
    let name :: fields := row | throw (IO.userError "missing RhoA window")
    let [threshold, cell, peak, duration] ← IO.ofExcept (fields.mapM numeric) |
      throw (IO.userError "invalid RhoA trace row")
    let some scores := checked[(name, threshold)]? | throw (IO.userError "missing scores for trace row")
    if seen.contains (name, threshold, cell) then throw (IO.userError "duplicate trace score")
    checkTrace scores cell peak duration
    seen := seen.insert (name, threshold, cell)
  unless seen.size == 300 do throw (IO.userError "incomplete RhoA trace replay")
  IO.println "RhoA: 300 trace scores, 15 threshold-window summaries"

  let sensitivity ← checkedRows (root / "rhoa-sensitivity.tsv")
    "threshold_40\tradius_2000\tgap_1e18\tpeak_lists\tresidence_lists\tmin_exchange\tmax_exchange"
  let mut thresholds : List Nat := []
  for row in sensitivity do
    let threshold :: values ← IO.ofExcept (row.mapM numeric) | throw (IO.userError "missing perturbation threshold")
    let some scores := checked[("primary", threshold)]? | throw (IO.userError "missing primary scores")
    checkSensitivity scores values
    thresholds := threshold :: thresholds
  unless thresholds.reverse == [40, 41] do throw (IO.userError "incomplete RhoA perturbation replay")
