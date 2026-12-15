import RhoDyn.WeightedChannel

open RhoDyn

private def parseCase (line : String) : Except String ((List Nat × Nat) × Option Nat) := do
  let [rates, draw, index] := line.splitOn "\t" | throw "invalid channel case fields"
  let some weights := (rates.splitOn ",").mapM String.toNat? | throw "invalid channel rate"
  let some target := draw.toNat? | throw "invalid channel draw"
  let observed ← if index == "-" then pure none else
    match index.toNat? with
    | some value => pure (some value)
    | none => throw "invalid channel index"
  unless 1 ≤ weights.length && weights.length ≤ 4 && weights.all (· ≤ 3) &&
      target ≤ weights.sum do
    throw "channel case outside the exact test grid"
  return ((weights, target), observed)

def main (args : List String) : IO Unit := do
  let [path] := args | throw (IO.userError "usage: CheckWeightedChannel CHANNEL_CASES_TSV")
  let rows ← IO.FS.lines path
  unless rows[0]? == some "rates\tdraw\tindex" do throw (IO.userError "unexpected channel case header")
  let mut seen : Std.HashSet (List Nat × Nat) := {}
  for row in rows.toList.drop 1 do
    let (key, chosen) ← IO.ofExcept (parseCase row)
    let (rates, draw) := key
    if seen.contains key then throw (IO.userError s!"duplicate channel case {key}")
    unless weightedChannel draw rates == chosen do
      throw (IO.userError s!"exact lattice channel disagrees for rates {rates}, draw {draw}")
    seen := seen.insert key
  -- For width n there are 4^n rate vectors and 1 + sum(rates) draws each.
  let expected := ([1, 2, 3, 4].map (fun n => 4^n + n * 6 * 4^(n-1))).sum
  unless seen.size == expected do throw (IO.userError "incomplete channel case grid")
  IO.println s!"Weighted channel: Julia and Lean agree on all {seen.size} exact grid cases"
