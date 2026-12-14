"""Export parity inputs and oracle results from the frozen rc5 archive."""
import argparse
import csv
import importlib.util
import pathlib
import sys

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("rc5_source", type=pathlib.Path)
parser.add_argument("output", type=pathlib.Path)
args = parser.parse_args()
root = args.rc5_source.resolve()
sys.path.insert(0, str(root / "src"))
from rhodyn.residence import ResidenceWindow, score_records_with_exclusions
from rhodyn.schema import read_trajectory_csv

plugin = importlib.util.spec_from_file_location("shortlists", root / "scripts/compare_shortlists.py")
shortlists = importlib.util.module_from_spec(plugin)
plugin.loader.exec_module(shortlists)
args.output.mkdir()
def write(name, columns, rows):
    with (args.output / name).open("w", newline="") as stream:
        writer = csv.writer(stream, delimiter="\t", lineterminator="\n", quoting=csv.QUOTE_NONE)
        writer.writerow(columns)
        writer.writerows(rows)

def key(x):
    return x.condition, x.replicate, x.cell_id

for name, prefix, lower in (("erk", "erk_gpcr", .7623), ("drg", "drg_calcium", 10)):
    records, issues = read_trajectory_csv(root / "case_studies/stage7_public_signaling" /
                                         f"{prefix}_tidy_trajectories.csv")
    assert not issues
    scores, excluded = score_records_with_exclusions(records, ResidenceWindow(lower, 1e12))
    assert not excluded
    write(f"{name}-input.tsv", ("condition", "replicate", "cell_id", "time", "signal"),
          ((*key(x), x.time, x.signal) for x in records))
    write(f"{name}-scores.tsv", ("condition", "replicate", "cell_id", "n", "time", "fraction", "total",
                                "mean", "max", "min", "segments"),
          ((*key(x), x.n_points, x.residence_time, x.residence_fraction, x.total_time, x.mean_signal,
            x.max_signal, x.min_signal, ",".join(f"{z.start}:{z.end}:{z.duration}" for z in x.segments))
           for x in scores))
    rank, peak, duration = shortlists.comparison({key(x): x.max_signal for x in scores},
                                                {key(x): round(x.residence_fraction, 6) for x in scores},
                                                (len(scores)+3)//4)
    write(f"{name}-membership.tsv", ("condition", "replicate", "cell_id", "peak", "duration"),
          ((*k, int(k in peak), int(k in duration)) for k in sorted(peak | duration)))
    write(f"{name}-discordance.tsv", ("deterministic", "minimum", "maximum"),
          ([rank["identifier_order_discordance"], rank["admissible_discordance_minimum"],
            rank["admissible_discordance_maximum"]],))

# Compare every recorded field, including the reserve update after updating Src.
from rhodyn.models import ControllerParams, simulate_controller
from rhodyn.sim import Reaction, gillespie, tau_leap
from unittest.mock import patch

for name, options in (
    ("default", {}),
    ("nonintegral", dict(duration=0.3, dt=0.1)),
    ("clipped", dict(duration=3, dt=1, initial_reserve=1.5,
                     params=ControllerParams(reserve_recovery=0, reserve_decay=10))),
):
    records = simulate_controller(**options)
    keys = list(records[0])
    write(f"controller-{name}.tsv", keys, ([row[k] for k in keys] for row in records))

birth = Reaction("birth", {"x": 1.0}, lambda state: 2.0)
product = Reaction("product", {"y": 1.0}, lambda state: state["x"])

class ReplayUniform:
    def __init__(self, values):
        self.values = iter(values)

    def random(self):
        return next(self.values)

for name, simulator, options, uniforms in (
    ("direct", gillespie, dict(duration=0.15), [0.5, 0.1]),
    ("tau", tau_leap, dict(duration=0.5, tau=1), [0.8, 0.4, 0.2, 0.8, 0.4, 0.2]),
):
    with patch("rhodyn.sim.random.Random", return_value=ReplayUniform(uniforms)):
        rows = simulator({"x": 0.0, "y": 0.0}, [birth, product], **options)
    write(f"stochastic-{name}.tsv", ("time", "x", "y"), ((t, s["x"], s["y"]) for t, s in rows))
