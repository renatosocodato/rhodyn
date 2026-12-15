import RhoDyn.Rounding

private def checkLine (line : String) : Except String (String × String × String × String) := do
  let [cohort, condition, replicate, cell, lower, upper, times, signals, numerator, denominator, key] :=
    line.splitOn "\t" | throw "expected eleven tab-separated fields"
  unless cohort == "erk" || cohort == "drg" do throw "unknown cohort"
  if condition.isEmpty || replicate.isEmpty || cell.isEmpty then throw "missing trajectory identity"
  let some low := lower.toInt? | throw "invalid lower bound"
  let some high := upper.toInt? | throw "invalid upper bound"
  if high < low then throw "reversed window bounds"
  let some ticks := (times.splitOn ",").mapM String.toNat? | throw "invalid time tick"
  let some values := (signals.splitOn ",").mapM String.toInt? | throw "invalid signal value"
  unless ticks.length == values.length && ticks.length ≥ 2 do throw "unaligned or short trajectory"
  unless ticks.head? == some 0 do throw "trajectory must start at tick zero"
  unless ticks.zip (ticks.drop 1) |>.all (fun (t, u) => t < u) do
    throw "time ticks must strictly increase"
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
  if RhoDyn.residenceRankKey 6 low high samples != expected then
    throw s!"ranking key disagrees for {cohort}/{condition}/{replicate}/{cell}"
  return (cohort, condition, replicate, cell)

/-- Check the exact residence rounding on both complete frozen cohorts. -/
def main (args : List String) : IO Unit := do
  let [path] := args | throw (IO.userError "usage: CheckRankingKeys FILE")
  let mut seen : Std.HashSet (String × String × String × String) := {}
  let mut erk := 0
  let mut drg := 0
  for line in ← IO.FS.lines path do
    let row ← IO.ofExcept (checkLine line)
    if seen.contains row then throw (IO.userError "duplicate trajectory identity")
    seen := seen.insert row
    if row.1 == "erk" then erk := erk + 1 else drg := drg + 1
  unless erk == 180 && drg == 360 do
    throw (IO.userError s!"unexpected cohort sizes: ERK {erk}, DRG {drg}")
  IO.println s!"Exact residence fractions and ranking keys agree for ERK {erk} and DRG {drg} trajectories"
