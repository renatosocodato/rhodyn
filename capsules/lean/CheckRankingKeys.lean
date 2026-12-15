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
    Except String (Identity × Nat) := do
  let [cohort, condition, replicate, cell, lower, upper, timeUnits, signalUnits, times, signals,
      numerator, denominator, key] := line.splitOn "\t" | throw "expected thirteen tab-separated fields"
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
  if RhoDyn.residenceRankKey 6 low high samples != expected then
    throw s!"ranking key disagrees for {cohort}/{condition}/{replicate}/{cell}"
  return (identity, ticks.length)

/-- Check the exact residence rounding on both complete frozen cohorts. -/
def main (args : List String) : IO Unit := do
  let [reference, path] := args | throw (IO.userError "usage: CheckRankingKeys BINARY64_INPUT JULIA_KEYS")
  let mut source : Std.HashMap Identity BinaryTrace := {}
  let lines ← IO.FS.lines reference
  unless lines[0]? == some "cohort\tcondition\treplicate\tcell_id\tlow\thigh\ttimes\tsignals" do
    throw (IO.userError "invalid binary64 reference header")
  for line in lines.toList.drop 1 do
    let (identity, trace) ← IO.ofExcept (readBinaryTrace line)
    if source.contains identity then throw (IO.userError "duplicate binary64 trajectory identity")
    source := source.insert identity trace
  let mut seen : Std.HashSet Identity := {}
  let mut erk := 0
  let mut drg := 0
  let mut points := 0
  for line in ← IO.FS.lines path do
    let (row, count) ← IO.ofExcept (checkLine source line)
    if seen.contains row then throw (IO.userError "duplicate trajectory identity")
    seen := seen.insert row
    if row.1 == "erk" then erk := erk + 1 else drg := drg + 1
    points := points + count
  unless erk == 180 && drg == 360 && source.size == seen.size do
    throw (IO.userError s!"unexpected cohort sizes: ERK {erk}, DRG {drg}, source {source.size}")
  IO.println s!"Exact binary64 lattice agrees at {points} sample pairs"
  IO.println s!"Exact residence fractions and ranking keys agree for ERK {erk} and DRG {drg} trajectories"
