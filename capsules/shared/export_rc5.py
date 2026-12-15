"""Export parity inputs and oracle results from the frozen rc5 archive."""
import argparse
import csv
from collections import defaultdict
import importlib.util
import pathlib
import sys
import struct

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

def binary64_word(value):
    return int.from_bytes(struct.pack(">d", value), "big")

binary64_rows = []
for name, prefix, lower in (("erk", "erk_gpcr", .7623), ("drg", "drg_calcium", 10)):
    records, issues = read_trajectory_csv(root / "case_studies/stage7_public_signaling" /
                                         f"{prefix}_tidy_trajectories.csv")
    assert not issues
    groups = defaultdict(list)
    for record in records:
        groups[key(record)].append((record.time, record.signal))
    for identity, trace in sorted(groups.items()):
        # Order numeric times before encoding words so that negative times sort correctly.
        times, signals = zip(*sorted(trace, key=lambda sample: sample[0]))
        binary64_rows.append((
            name, *identity, binary64_word(lower), binary64_word(1e12),
            ",".join(str(binary64_word(time)) for time in times),
            ",".join(str(binary64_word(signal)) for signal in signals),
        ))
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

write("binary64-input.tsv", ("cohort", "condition", "replicate", "cell_id", "low", "high", "times", "signals"),
      binary64_rows)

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

# These tiny images cover inline SHORT values, external strip tables,
# integer label preservation, and both byte orders.
from rhodyn.ctc import read_uncompressed_grayscale_tiff, ctc_mask_to_feature_records


def synthetic_tiff(endian, bits, pixels):
    header = [(256, 4, 1, 3), (257, 4, 1, 2), (258, 3, 1, bits),
              (259, 3, 1, 1), (262, 3, 1, 1), (277, 3, 1, 1),
              (278, 4, 1, 1)]
    tables_offset = 8 + 2 + 12 * (len(header) + 2) + 4
    strip_size = 3 * (bits // 8)
    pixel_offset = tables_offset + 16
    header.extend(((273, 4, 2, tables_offset), (279, 4, 2, tables_offset + 8)))
    stream = bytearray(b"II" if endian == "<" else b"MM")
    stream.extend(struct.pack(endian + "HIH", 42, 8, len(header)))
    for tag, kind, count, value in header:
        stream.extend(struct.pack(endian + "HHI", tag, kind, count))
        if kind == 3:
            stream.extend(struct.pack(endian + "HH", value, 0))
        else:
            stream.extend(struct.pack(endian + "I", value))
    stream.extend(struct.pack(endian + "IIIII", 0, pixel_offset,
                              pixel_offset + strip_size, strip_size, strip_size))
    encoding = "B" if bits == 8 else "H"
    stream.extend(struct.pack(endian + encoding * len(pixels), *pixels))
    return bytes(stream)


for tag, endian in (("little", "<"), ("big", ">")):
    mask = synthetic_tiff(endian, 16, [0, 257, 257, 2, 2, 2])
    image = synthetic_tiff(endian, 8, [10, 20, 30, 100, 110, 120])
    (args.output / f"ctc-{tag}-mask.tif").write_bytes(mask)
    (args.output / f"ctc-{tag}-intensity.tif").write_bytes(image)
    records = ctc_mask_to_feature_records(read_uncompressed_grayscale_tiff(mask), frame=5,
               intensity_image=read_uncompressed_grayscale_tiff(image), sequence="03")
    write(f"ctc-{tag}-features.tsv", ("track_id", "frame", "x", "y", "area", "intensity", "sequence"),
          ((r.track_id, r.frame, r.x, r.y, r.area, r.intensity, r.sequence) for r in records))

# Compare the 11 deterministic baselines on every frozen public trajectory
# and on small traces that hit singleton and equality branches.
import json
from collections import defaultdict
from dataclasses import asdict
from rhodyn.schema import TrajectoryRecord
from rhodyn.named_baselines import trajectory_features, named_baseline_decisions
from rhodyn.method_object import (trajectory_method_decision, reserve_method_decision,
                                 coupling_method_decision, routed_output_method_decision)
from rhodyn.coupling import equivalence_from_interval
from rhodyn.compare import ModelFit

benchmark = {}
for cohort,prefix in (("erk","erk_gpcr"),("drg","drg_calcium")):
    observations, issues = read_trajectory_csv(root / "case_studies/stage7_public_signaling" /
                                                f"{prefix}_tidy_trajectories.csv")
    assert not issues
    grouped = defaultdict(list)
    for row in observations:
        grouped[key(row)].append(row)
    for group, trace in grouped.items():
        benchmark["|".join((cohort,*group))] = trace
for i, (times, values) in enumerate((
        ([3],[.85]), ([0,1,3,7],[.35,.75,.75,.35]), ([0,1,2,3],[.85,.85,.85,.85]),
        ([0,1,2,5],[.9,.35,.9,.35]), ([0,2,2,6],[.1,.4,.7,.9]))):
    benchmark[f"edge{i}"] = [TrajectoryRecord(str(i),t,"edge",v) for t,v in zip(times,values)]

with (args.output/"named-baselines.jsonl").open("w") as stream:
    for case, trace in benchmark.items():
        summary = trajectory_features(case,trace)
        expected = named_baseline_decisions(summary)
        projection = ("case_id","method_family","method","call","score","parameters",
                      "direct_package","direct_package_used","implementation")
        payload = dict(case=case, rows=[asdict(r) for r in trace],features=asdict(summary),
                       decisions=[{k: getattr(r,k) for k in projection} for r in expected])
        stream.write(json.dumps(payload)+"\n")

def decision_case(kind, arguments, value):
    record = asdict(value)
    record.pop("interpretation_boundary")
    if kind == "trace":
        arguments = {**arguments, "records": [asdict(r) for r in trace], "window": [0.35,0.75]}
    return dict(kind=kind, arguments=arguments, expected=record)

method_cases = []
trace = benchmark["edge1"]
for comparator in ("peak","endpoint","mean"):
    for width in (.25,.250001):
        arguments = dict(comparator=comparator,uncertainty_width=width)
        value = trajectory_method_decision("trace",trace,ResidenceWindow(.35,.75),**arguments)
        method_cases.append(decision_case("trace",arguments,value))
for width in (.25,.26):
    for reserve in (.30,.5,.7):
        method_cases.append(decision_case("reserve",dict(value=reserve,width=width),
                            reserve_method_decision("reserve",reserve,uncertainty_width=width)))
for lo, hi, mass in ((-.2,.2,None),(-.2,.2,.9),(.2,.3,None),(.21,.3,None),(-.6,-.21,None)):
    interval=equivalence_from_interval(0,lo,hi,.2,rope_mass=mass)
    method_cases.append(decision_case("coupling",asdict(interval),coupling_method_decision("coupling",interval)))
for best, gap in (("routed",9.99),("routed",10),("simple",10)):
    fits=[ModelFit(best,5,0,0,0,0),ModelFit("other",5,0,0,0,gap)]
    method_cases.append(decision_case("routed",[asdict(r) for r in fits],
                        routed_output_method_decision("routed",fits)))
(args.output/"method-decisions.json").write_text(json.dumps(method_cases))
