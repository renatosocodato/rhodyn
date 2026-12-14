"""Compare the native benchmark with the deterministic archived rc5 fallback."""
import csv
import importlib.util
import math
from pathlib import Path
import subprocess
import sys
import tempfile

root=Path(sys.argv[1]).resolve()
sys.path.insert(0,str(root/"src"))
spec=importlib.util.spec_from_file_location("frozen_named_benchmark",root/"scripts/run_stage10_2_named_benchmarking.py")
archived=importlib.util.module_from_spec(spec)
spec.loader.exec_module(archived)
archived.dependency_available=lambda _: False
base=root/"case_studies/stage7_public_signaling"
julia=Path(__file__).resolve().parents[1]/"julia"

def compare(want, got):
    assert len(want)==len(got), (len(want),len(got))
    excluded={"direct_package_available","implementation","interpretation_boundary"}
    for i,(before,after) in enumerate(zip(want,got)):
        assert set(before)==set(after),(set(before),set(after))
        for name,value in before.items():
            if name in excluded:
                continue
            actual=after[name]
            if isinstance(value,(int,float)):
                assert math.isclose(value,float(actual),abs_tol=1e-10,rel_tol=0),(i,name,value,actual)
            else:
                assert str(value)==actual,(i,name,value,actual)

with tempfile.TemporaryDirectory() as work:
    subprocess.run(["julia","--startup-file=no",f"--project={julia}",str(julia/"bin/rhodyn-benchmark.jl"),
        str(base/"drg_calcium_tidy_trajectories.csv"),str(base/"erk_gpcr_tidy_trajectories.csv"),work],check=True)
    cases=archived.evaluate_synthetic_named_baselines()
    expected={"cases":cases,"features":archived.synthetic_feature_rows(),
        "accuracy":archived.summarize_synthetic_accuracy(cases),"public_rows":archived.summarize_public_inputs()}
    for name,want in expected.items():
        with (Path(work)/f"named_benchmark_{name}.csv").open() as stream:
            compare(want,list(csv.DictReader(stream)))
        print(name,len(want),"rows match the deterministic rc5 benchmark")
