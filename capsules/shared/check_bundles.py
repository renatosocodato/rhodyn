"""Compare the content and transport of Julia bundles with the archived rc5 exports."""
import argparse
import csv
import hashlib
import io
import json
import math
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("rc5", type=Path)
args = parser.parse_args()
root = args.rc5.resolve()
sys.path.insert(0, str(root / "src"))
from rhodyn.backend_core import build_analysis_bundle

def compare(a, b, path=""):
    if isinstance(a, dict) and isinstance(b, dict):
        assert a.keys() == b.keys(), (path, a.keys(), b.keys())
        for key in a.keys() - {"software_version", "input_hash", "job_id", "bytes", "sha256"}:
            compare(a[key], b[key], path + "/" + key)
    elif isinstance(a, list) and isinstance(b, list):
        assert len(a) == len(b), (path, a, b)
        for i, (x, y) in enumerate(zip(a, b)):
            compare(x, y, f"{path}/{i}")
    elif isinstance(a, float) and isinstance(b, (int, float)):
        assert math.isclose(a, b, rel_tol=0, abs_tol=1e-10), (path, a, b)
    else:
        assert a == b, (path, a, b)


fixture_names = {
    "validate": "schemas_validate",
    "score_residence": "residence_score",
    "decide_coupling": "coupling_decide",
    "summarize_reserve": "reserve_summarize",
    "compare_models": "models_compare",
    "export_markdown": "reports_markdown",
}
fixtures = root / "api/stage4/fixtures"
requests = []
for operation, name in fixture_names.items():
    raw = json.loads((fixtures / f"{name}.request.json").read_text())
    requests.append(dict(operation=operation, rows=raw["rows"],
                         parameters={k:v for k,v in raw.items() if k != "rows"}))
requests.extend([
    dict(operation="validate", rows=[], parameters=dict(kind="endpoint")),
    dict(operation="score_residence", rows=[dict(condition="sample", cell_id="001", time=-1, signal=1)],
         parameters=dict(low=0, high=2)),
])

upload_csv = 'cell_id,time,condition,signal,replicate\n0001,0,"c, α",1.0,003\n0001,1,"c, α",2.0,003\n'
upload_rows = list(csv.DictReader(io.StringIO(upload_csv)))
upload = dict(operation="score_residence", parameters=dict(low=0.0, high=2.0),
              rows=upload_rows, csv=upload_csv)
requests.append(upload)

runner = """
using RhoDyn, HTTP, JSON3
server=HTTP.serve!(RhoDyn.service_handler,"127.0.0.1",0; listenany=true,verbose=-1)
base="http://127.0.0.1:$(HTTP.Servers.port(server))"
try
    for (index,payload) in enumerate(JSON3.read(read(ARGS[1],String)))
        headers=["Content-Type"=>"application/json"]
        first=HTTP.post(base*"/jobs/bundle",headers,JSON3.write(payload);retry=false)
        second=HTTP.post(base*"/jobs/bundle",headers,JSON3.write(payload);retry=false)
        @assert first.body==second.body
        if haskey(payload,"csv")
            options = ["operation"=>String(payload.operation), "parameters_json"=>JSON3.write(payload.parameters)]
            params=HTTP.URI(;query=options).query
            url=base*"/jobs/upload/bundle?"*params
            csv_headers=["Content-Type"=>"text/csv; charset=utf-8"]
            csv="\\ufeff"*String(payload.csv)
            uploaded=HTTP.post(url,csv_headers,csv;retry=false)
            @assert uploaded.body==first.body
            score=HTTP.post(base*"/jobs/upload/run?"*params,csv_headers,csv;retry=false)
            direct_score=HTTP.post(base*"/jobs/run",headers,JSON3.write(payload);retry=false)
            @assert JSON3.read(score.body)==JSON3.read(direct_score.body)
            blank=HTTP.post(url,csv_headers," ";status_exception=false,retry=false)
            @assert blank.status==400 && JSON3.read(blank.body).status=="fail"
        end
        path=joinpath(ARGS[2],"$index.zip")
        direct=write_analysis_bundle(path,String(payload.operation),payload.rows;parameters=payload.parameters)
        @assert direct.data==first.body
        println(JSON3.write((;content_type=HTTP.header(first,"Content-Type"),
            sha256=HTTP.header(first,"X-RhoDyn-Bundle-SHA256"),
            disposition=HTTP.header(first,"Content-Disposition"))))
    end
    error=HTTP.post(base*"/jobs/bundle",["Content-Type"=>"application/json"],
        JSON3.write((;operation="unknown",rows=[]));status_exception=false,retry=false)
    @assert error.status==400 && JSON3.read(error.body).status=="fail"
finally
    close(server)
end
"""

def zip_table(archive, name):
    return list(csv.DictReader(io.StringIO(archive.read(name).decode())))


def compare_result_rows(reference, actual):
    assert len(reference) == len(actual)
    for expected, observed in zip(reference, actual):
        assert expected.keys() == observed.keys()
        for key in expected:
            left, right = expected[key], observed[key]
            if left.startswith(("{", "[")):
                compare(json.loads(left), json.loads(right), f"result_rows.csv/{key}")
            elif left in ("True", "False"):
                assert left.lower() == right.lower(), (key, left, right)
            elif left != right:
                assert math.isclose(float(left), float(right), rel_tol=0, abs_tol=1e-10), (key, left, right)


julia = Path(__file__).resolve().parents[1] / "julia"
with tempfile.TemporaryDirectory() as work:
    inputs = Path(work) / "requests.json"
    inputs.write_text(json.dumps(requests))
    out = subprocess.check_output(
        ["julia", "--startup-file=no", f"--project={julia}", "-e", runner, str(inputs), work], text=True)
    metadata = [json.loads(line) for line in out.splitlines()]
    assert len(metadata) == len(requests)
    for i, (request, info) in enumerate(zip(requests, metadata), 1):
        byte_data = (Path(work) / f"{i}.zip").read_bytes()
        assert info["sha256"] == hashlib.sha256(byte_data).hexdigest()
        assert info["content_type"] == "application/zip"
        reference = build_analysis_bundle(request["operation"], request["rows"], parameters=request["parameters"])
        with zipfile.ZipFile(io.BytesIO(byte_data)) as got, zipfile.ZipFile(io.BytesIO(reference.data)) as want:
            assert got.testzip() is None
            assert all(member.date_time == (1980, 1, 1, 0, 0, 0) for member in got.infolist())
            assert got.namelist() == want.namelist() == sorted(want.namelist())
            manifest = json.loads(got.read("manifest.json"))
            for payload in manifest["files"]:
                member = got.read(payload["path"])
                assert payload["bytes"] == len(member)
                assert payload["sha256"] == hashlib.sha256(member).hexdigest()
            assert [item["path"] for item in manifest["files"]] == [n for n in got.namelist() if n != "manifest.json"]
            assert info["disposition"] == f'attachment; filename="rhodyn_{request["operation"]}_{manifest["job"]["job_id"]}.zip"'
            for name in ("manifest.json", "parameter_provenance.json", "parameters.json", "result.json"):
                compare(json.loads(want.read(name)), json.loads(got.read(name)), request["operation"] + "/" + name)
            assert zip_table(want, "input_rows.csv") == zip_table(got, "input_rows.csv")
            compare_result_rows(zip_table(want, "result_rows.csv"), zip_table(got, "result_rows.csv"))
print(f"{len(requests)} Julia bundles match rc5 structure, analytical payloads and provenance over HTTP, including a UTF-8 CSV upload")
