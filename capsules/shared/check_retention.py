"""Compare the Julia oldest-first retention plan with the frozen Python store."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

reference = Path(sys.argv[1]).resolve()
sys.path.insert(0, str(reference / "src"))
from rhodyn.backend_core import FileJobStore, JobRetentionPolicy

jobs = [
    dict(job_id=f"{i:020x}", stored_at_epoch=time, bundle_bytes=size)
    for i, time, size in [(4,14,30),(1,5,0),(3,12,8),(2,12,5),(5,14,2)]
]
now=18
policies = [
    dict(max_age_seconds=6), dict(max_jobs=2), dict(max_bytes=2),
    dict(max_jobs=2,max_bytes=3,max_age_seconds=6), dict(max_bytes=1),
    dict(max_jobs=0), dict(max_jobs=-1,max_bytes=0), dict(max_age_seconds=4,max_bytes=40),
]
runner = """
using RhoDyn, JSON3
jobs, now, policies = JSON3.read(read(ARGS[1],String))
for p in policies
    policy=JobRetentionPolicy(;max_jobs=get(p,"max_jobs",nothing),
        max_bytes=get(p,"max_bytes",nothing),max_age_seconds=get(p,"max_age_seconds",nothing))
    println(JSON3.write(RhoDyn.retention_view(jobs,policy,now)))
end
"""
julia = Path(__file__).resolve().parents[1] / "julia"
with tempfile.TemporaryDirectory() as work:
    directory = Path(work)
    inputs = directory / "fixtures.json"
    inputs.write_text(json.dumps([jobs, now, policies]))
    for job in jobs:
        path = directory / job["job_id"]
        path.mkdir()
        (path / "job.json").write_text(json.dumps(job))
    out = subprocess.check_output(
        ["julia", "--startup-file=no", f"--project={julia}", "-e", runner, str(inputs)], text=True)
    records = [json.loads(line) for line in out.splitlines()]
    assert len(records) == len(policies)
    for options, got in zip(policies, records):
        want = FileJobStore(directory, retention_policy=JobRetentionPolicy(**options)).prune(
            now_epoch=now, dry_run=True)
        assert got["removed"] == want["removed_jobs"], (options, got, want)
        assert got["kept"] == want["kept_jobs"], (options, got, want)
print(f"{len(records)} retention plans match the Python dry-run result")
