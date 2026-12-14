"""Check the Julia HTTP handler against archived rc5 backend operations."""
import argparse
import json
import math
from pathlib import Path
import subprocess
import sys
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("rc5", type=Path)
args = parser.parse_args()
root = args.rc5.resolve()
sys.path.insert(0, str(root / "src"))
from rhodyn.backend_core import run_backend_operation
from rhodyn.report import to_plain

routes = {
    "schemas_validate": ("/schemas/validate", "validate"),
    "residence_score": ("/residence/score", "score_residence"),
    "coupling_decide": ("/coupling/decide", "decide_coupling"),
    "reserve_summarize": ("/reserve/summarize", "summarize_reserve"),
    "models_compare": ("/models/compare", "compare_models"),
    "reports_markdown": ("/reports/markdown", "export_markdown"),
    "jobs_run": ("/jobs/run", "score_residence"),
}

def compare(a, b, trail=""):
    if isinstance(a, dict) and isinstance(b, dict):
        assert a.keys() == b.keys(), (trail, a.keys(), b.keys())
        for key in a:
            if key not in {"software_version", "input_hash", "job_id"}:
                compare(a[key], b[key], trail + "/" + key)
    elif isinstance(a, list) and isinstance(b, list):
        assert len(a) == len(b), (trail, len(a), len(b))
        for i, (x, y) in enumerate(zip(a, b)):
            compare(x, y, f"{trail}/{i}")
    elif isinstance(a, float) and isinstance(b, (int, float)):
        assert math.isclose(a, b, rel_tol=0, abs_tol=1e-10), (trail, a, b)
    elif trail.endswith("/message") and a == "expected numeric value, got ''":
        # The Julia CSV reader renders an empty string with double quotes.
        assert b == 'expected numeric value, got ""', (trail, a, b)
    else:
        assert a == b, (trail, a, b)

fixtures = root / "api/stage4/fixtures"
requests = []
expected = []
for name, (route, operation) in routes.items():
    payload = json.loads((fixtures / f"{name}.request.json").read_text())
    parameters = {**payload.get("parameters", {}),
                  **{k: v for k,v in payload.items() if k not in {"rows","parameters","operation"}}}
    requests.append(dict(method="POST", path=route, payload=payload))
    expected.append(to_plain(run_backend_operation(operation,payload["rows"],parameters=parameters)))

additional = [
    dict(operation="validate", rows=[dict(condition="sample",cell_id="001",time=0,ratio=0.4)],
         parameters=dict(signal_column="ratio")),
    dict(operation="validate", rows=[], parameters=dict(kind="endpoint")),
    dict(operation="compare_models",rows=[dict(model="m",endpoint="e",observed=1,predicted=None)]),
    dict(operation="score_residence", rows=[
         dict(condition="case",replicate=rep,cell_id="001",time=t,signal=0.5)
         for rep, t in [("r1",0),("r2",0),("r1",1)]],parameters=dict(low=0.35,high=0.75)),
    dict(operation="score_residence",rows=[dict(condition="case",cell_id="x",time=-1,signal=0.55)],
         parameters=dict(low=0.35,high=0.75)),
]
for data in additional:
    requests.append(dict(method="POST",path="/jobs/run",payload=data))
    expected.append(to_plain(run_backend_operation(data["operation"],data["rows"],
                                                   parameters=data.get("parameters"))))
# Verify transport routing and failures against the documented shape.
requests.extend([
    dict(method="GET", path="/health", payload={}),
    dict(method="GET", path="/schemas", payload={}),
    dict(method="GET", path="/unknown", payload={}),
    dict(method="GET", path="/jobs/run", payload={}),
    dict(method="POST", path="/jobs/run", payload=dict(operation="unknown",rows=[])),
])
julia = Path(__file__).resolve().parents[1] / "julia"
runner = """
using RhoDyn, HTTP, JSON3
server = HTTP.serve!(RhoDyn.service_handler, "127.0.0.1", 0; listenany=true, verbose=-1)
base = "http://127.0.0.1:$(HTTP.Servers.port(server))"
try
    for fixture in JSON3.read(read(ARGS[1],String))
        response=HTTP.request(String(fixture.method),base*String(fixture.path),
            ["Content-Type"=>"application/json"],JSON3.write(fixture.payload);status_exception=false,retry=false)
        println(JSON3.write((;status=response.status,body=JSON3.read(response.body))))
    end
finally
    close(server)
end
"""
with tempfile.TemporaryDirectory() as work:
    inputs = Path(work) / "requests.json"
    inputs.write_text(json.dumps(requests))
    out = subprocess.check_output(["julia","--startup-file=no",f"--project={julia}","-e",runner,str(inputs)],text=True)
    actual = [json.loads(line) for line in out.splitlines()]

assert len(actual) == len(requests)
for req, want, result in zip(requests, expected, actual):
    assert result["status"]==200, (req["path"],result)
    compare(want,result["body"],req["path"])
    job=result["body"]["job"]
    assert len(job["job_id"])==20 and len(job["input_hash"])==64
health, schemas, missing, method, unknown=actual[len(expected):]
assert health["status"]==schemas["status"]==200 and schemas["body"]["status"]=="pass"
assert (missing["status"],method["status"])==(404,405)
assert unknown["body"]["status"]=="fail"
assert actual[1]["body"]["job"]["job_id"] == actual[6]["body"]["job"]["job_id"]
print(f"{len(expected)} service responses match rc5 analytical payloads over HTTP")
