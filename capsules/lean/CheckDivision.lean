import RhoDyn.Endpoint
import RhoDyn.Quantile
import RhoDyn.Trapezoid

open RhoDyn

private structure Cell where
  source : String
  row : Nat
  positive : Bool
  signals : List Int

private def parseCell (line : String) : Except String (String × Cell) := do
  let [cohort, source, row, label, values] := line.splitOn "\t" | throw "invalid division track fields"
  let some i := row.toNat? | throw "invalid source row"
  let some samples := (values.splitOn ",").mapM String.toInt? | throw "invalid decimal lattice"
  unless i > 0 && (label == "0" || label == "1") do throw "invalid source row or division label"
  unless if cohort == "RPE" then source == "RPE" else source == "divided" || source == "undivided" do
    throw "invalid division source"
  unless cohort == "RPE" || (label == "1") == (source == "divided") do
    throw "division label disagrees with source partition"
  return (cohort, ⟨source, i, label == "1", samples⟩)

private def counts (cells : List Cell) (scores : List Int) : Except String (List Int) := do
  let n := cells.length
  let places := (n + 3) / 4
  let some cutoff := (scores.mergeSort (· ≥ ·))[places-1]? | throw "missing division cutoff"
  let pairs := scores.zip cells
  let fixed := pairs.filter (fun (score, _) => score > cutoff)
  let tied := pairs.filter (fun (score, _) => score == cutoff)
  let slots := places - fixed.length
  unless scores.length == n && fixed.length < places && slots ≤ tied.length do
    throw "invalid division list size"
  let positive := fun (c : Cell) => if c.positive then (1 : Int) else 0
  let (lo, hi) := endpointSumBounds ((fixed.map (positive ∘ Prod.snd)).sum)
    (tied.map (positive ∘ Prod.snd)) slots
  return [n, cells.countP (·.positive), places, lo, hi, tied.length]

private def readRows (expectedHeader : String) (path : String) : IO (List String) := do
  let rows ← IO.FS.lines path
  unless rows[0]? == some expectedHeader do throw (IO.userError s!"unexpected header in {path}")
  return rows.toList.drop 1

private def checkedScores (cells : List Cell) (frames : Nat) (checks : List Int) :
    Except String (List (String × List Int)) := do
  unless !cells.isEmpty && cells.all (fun c => c.signals.length == frames) do
    throw "wrong division scoring window length"
  let pool := (cells.flatMap (·.signals)).mergeSort
  let index := 3 * (pool.length - 1)
  let rank := index / 4
  let remainder := index % 4
  let some lower := pool[rank]? | throw "missing lower threshold order statistic"
  let some upper := pool[rank + (if remainder == 0 then 0 else 1)]? |
    throw "missing upper threshold order statistic"
  let threshold := quartileNumerator remainder lower upper
  let duration := cells.map (fun c => ((c.signals.dropLast).countP (4 * · ≥ threshold) : Int))
  let size := (cells.length + 3) / 4
  let some cutoff := (duration.mergeSort (· ≥ ·))[size-1]? | throw "missing residence cutoff"
  let slots := size - duration.countP (· > cutoff)
  unless checks == [threshold, duration.sum, cutoff, slots] do
    throw "division quartile or residence differs from the reference"
  unless remainder == 0 || cells.all (fun c => c.signals.all (fun x =>
    (4*x ≥ threshold) == (x ≥ upper))) do
    throw "division interpolation and neighbouring-order-statistic classification differ"
  let peak := cells.map (fun c => c.signals.foldl max (c.signals.headD 0))
  let area := cells.map (fun c =>
    trapezoidHeight (trapezoidTerms ((List.range frames).zip c.signals)))
  return [("peak", peak), ("area", area), ("residence", duration)]

def main (args : List String) : IO Unit := do
  let [tracks, cohorts, bounds] := args |
    throw (IO.userError "usage: CheckDivision TRACKS COHORT_REFERENCES COUNT_REFERENCES")
  let mut seenCells : Std.HashSet (String × String × Nat) := {}
  let mut groups : Std.HashMap String (List Cell) := {}
  for line in ← readRows "cohort\tsource\trow\tdivided\tsignals" tracks do
    let (cohort, cell) ← IO.ofExcept (parseCell line)
    let id := (cohort, cell.source, cell.row)
    if seenCells.contains id then throw (IO.userError "duplicate division cell identity")
    seenCells := seenCells.insert id
    groups := groups.insert cohort (cell :: groups[cohort]?.getD [])
  unless groups.size == 5 && seenCells.size == 2798 do
    throw (IO.userError "incomplete division tracks")
  let mut computed : Std.HashMap (String × String) (List Int) := {}
  for line in ← readRows "cohort\tframes\tthreshold_numerator\tresidence_total\tresidence_cutoff\tresidence_slots" cohorts do
    let cohort :: frameText :: diagnostics := line.splitOn "\t" |
      throw (IO.userError "invalid division cohort reference")
    let some frames := frameText.toNat? | throw (IO.userError "invalid reference frame count")
    let some checks := diagnostics.mapM String.toInt? |
      throw (IO.userError "invalid division diagnostics")
    let some cells := groups[cohort]? | throw (IO.userError "missing reference cohort")
    for (method, scores) in ← IO.ofExcept (checkedScores cells frames checks) do
      if computed.contains (cohort, method) then throw (IO.userError "duplicate cohort reference")
      computed := computed.insert (cohort, method) (← IO.ofExcept (counts cells scores))
  let mut checked : Std.HashSet (String × String) := {}
  for line in ← readRows "cohort\tmethod\tcells\tpositive\tplaces\tminimum\tmaximum\ttied" bounds do
    let cohort :: method :: fields := line.splitOn "\t" | throw (IO.userError "invalid endpoint reference")
    let key := (cohort, method)
    let some expected := fields.mapM String.toInt? | throw (IO.userError "invalid reference counts")
    unless !checked.contains key && computed[key]? == some expected do
      throw (IO.userError s!"division endpoint disagrees for {cohort}/{method}")
    checked := checked.insert key
  unless computed.size == 15 && checked.size == 15 do
    throw (IO.userError "incomplete division endpoint reference")
  IO.println s!"Division: exact counts agree for {checked.size} cohort–score comparisons"
