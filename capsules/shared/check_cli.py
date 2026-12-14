"""Compare the Julia command outputs with the archived Python rc5 commands."""
import argparse
import csv
import json
import math
import os
from pathlib import Path
import subprocess
import sys
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("rc5", type=Path)
parser.add_argument("--public-lineage", type=Path, help="Optional checked-out CTC public subset")
args = parser.parse_args()
julia = Path(__file__).resolve().parents[1] / "julia"
baseline = args.rc5.resolve()
env = {**os.environ, "PYTHONPATH": str(baseline / "src")}


def compare(a, b, trail=""):
    if isinstance(a, dict) and isinstance(b, dict):
        assert a.keys() == b.keys(), (trail, a.keys(), b.keys())
        for key in a:
            if key != "software_version":
                compare(a[key], b[key], f"{trail}/{key}")
    elif isinstance(a, list) and isinstance(b, list):
        assert len(a) == len(b), (trail, len(a), len(b))
        for index, (first, second) in enumerate(zip(a, b)):
            compare(first, second, f"{trail}/{index}")
    elif isinstance(a, float) and isinstance(b, (float, int)):
        assert math.isclose(a, b, rel_tol=0, abs_tol=1e-10), (trail, a, b)
    else:
        assert a == b, (trail, a, b)


def run(launcher, arguments, code=0):
    p = subprocess.run([*launcher, *map(str, arguments)], text=True,
                       capture_output=True, env=env)
    assert p.returncode == code, (launcher, arguments, p.returncode, p.stderr, p.stdout[:500])
    return p.stdout


def compare_memberships(reference, actual):
    with open(reference) as a, open(actual) as b:
        x, y = list(csv.DictReader(a)), list(csv.DictReader(b))
    assert len(x) == len(y)
    for row_a, row_b in zip(x, y):
        for key in ("peak", "residence_fraction", "residence_ranking_score"):
            row_a[key], row_b[key] = float(row_a[key]), float(row_b[key])
    compare(x, y)


with tempfile.TemporaryDirectory() as work:
    temp = Path(work)
    inputs = {
        "trajectory": ('condition,replicate,cell_id,time,signal\n'
                       '"A, quoted",003,0001,2,0\n"A, quoted",003,0001,0,1\n'
                       '"A, quoted",003,0001,1,1\n'
                       '"A, quoted",004,0001,0,2\n"A, quoted",004,0001,1,0\n'
                       '"A, quoted",005,0001,0,2\n'),
        "endpoint": "model,endpoint,observed,predicted,weight\nfit,a,1,1,\nshifted,a,1,2,2\n",
        "coupling": "contrast,estimate,ci_low,ci_high,margin,rope_mass\nAB,0,-0.05,0.05,0.1,0.96\n"
                    "BA,0,-0.1,0.1,0.1,\n",
        "reserve": "sample_id,time,condition,response,replicate\n0001,0,A,1,003\n0001,1,A,3,003\n",
    }
    paths = {}
    for kind, body in inputs.items():
        path = temp / f"{kind}.csv"
        path.write_text(body)
        paths[kind] = path

    julia_cmd = ["julia", "--startup-file=no", f"--project={julia}"]
    py_cmd = [sys.executable, "-m", "rhodyn.cli"]
    trajectory = paths["trajectory"]
    commands = [
        *[(["validate", path, "--kind", kind], 0) for kind, path in paths.items()],
        (["score-residence", trajectory, "--low", 1, "--high", 2], 0),
        (["decide-coupling", paths["coupling"]], 0),
        (["summarize-reserve", paths["reserve"], "--floor", 0, "--ceiling", 4], 0),
        (["compare", paths["endpoint"], "--parameters", 2], 0),
        (["simulate", "--duration", 2], 0),
        (["sensitivity",trajectory,"--low-min",0,"--low-max",1,"--high-min",1,"--high-max",2], 0),
        (["export-markdown",paths["endpoint"]], 0),
    ]
    case_root = temp / "local_case"
    for folder in ("trajectory_tables", "model_outputs", "results"):
        (case_root / folder).mkdir(parents=True, exist_ok=True)
    (case_root / "trajectory_tables" / "sample.csv").write_text(inputs["trajectory"])
    (case_root / "model_outputs" / "fit.csv").write_text(inputs["endpoint"])
    (case_root / "results" / "invalid_coupling.csv").write_text("estimate,margin\n0,0.1\n")
    (case_root / "results" / ".ignored-reserve.csv").write_text(inputs["reserve"])
    commands.extend([
        (["paper-case-study"], 0),
        (["paper-case-study", "--data-root", case_root], 0),
        (["paper-case-study", "--data-root", temp / "absent"], 0),
    ])
    failed = temp / "failed.csv"
    failed.write_text("condition,cell_id,time,signal\nA,0001,-1,2\n")
    commands.append((["validate",failed],1))
    ctc_features = baseline / "examples/mlci_ctc_features.csv"
    lineage = baseline / "examples/mlci_man_track.txt"
    public_lineage = args.public_lineage.resolve() if args.public_lineage else lineage
    for signal in ("speed", "displacement", "area", "intensity"):
        commands.append((["ctc-to-trajectory",ctc_features,"--lineage",lineage,"--signal",signal],0))
    for signal in ("presence", "track_age", "normalized_track_age", "duration"):
        commands.append((["ctc-lineage-to-trajectory",public_lineage,"--signal",signal,"--max-tracks",10],0))
    invalid_lineage=temp/"invalid-lineage.txt"
    invalid_lineage.write_text("1 2 0 0\n")
    commands.append((["ctc-lineage-to-trajectory",invalid_lineage],1))
    modern = temp/"julia-commands.json"
    batches = [list(map(str, arguments)) for arguments,_ in commands]
    for name,prefix,threshold,size in [("erk","erk_gpcr",.7623,45),("drg","drg_calcium",10,90)]:
        path = baseline/"case_studies/stage7_public_signaling"/f"{prefix}_tidy_trajectories.csv"
        options = [path,"--low",threshold,"--high","1e12","--digits",6,"--size",size]
        run([sys.executable, str(baseline/"scripts/compare_shortlists.py")],
            [*options,"--out",temp/f"{name}-python"])
        batches.append(list(map(str,["shortlist",*options,"--out",temp/f"{name}-julia"])))
    modern.write_text(json.dumps(batches))
    batch_runner = """
      using RhoDyn, JSON3
      for args in JSON3.read(read(ARGS[1],String), Vector{Vector{String}})
          io = IOBuffer()
          code = RhoDyn.run_cli(args; output=io)
          println(JSON3.write((; code,response=String(take!(io)))))
      end
    """
    lines=run(julia_cmd,["-e",batch_runner,modern]).splitlines()
    assert len(lines)==len(batches)
    for (arguments, code), line in zip(commands,lines):
        actual = json.loads(line)
        assert actual["code"] == code, (arguments,actual)
        reference = json.loads(run(py_cmd,arguments,code))
        obtained = json.loads(actual["response"])
        if arguments[0] == "sensitivity":
            for old, new in zip(reference["curves"], obtained["curves"]):
                assert old["provenance"]["source"] == ""
                assert new["provenance"]["source"] == str(arguments[1])
                old["provenance"]["source"] = str(arguments[1])
        compare(reference,obtained,str(arguments[0]))
    for name,line in zip(("erk","drg"),lines[len(commands):]):
        assert json.loads(line)["code"]==0
        a,b = (temp/f"{name}-{lang}" for lang in ("python","julia"))
        compare(json.loads((a/"shortlist_summary.json").read_text()),json.loads((b/"shortlist_summary.json").read_text()))
        compare_memberships(a/"shortlist_membership.csv",b/"shortlist_membership.csv")
        print(f"{name}: all shortlist fields and identities match")
    print(f"{len(commands)} rc5 command responses match")
