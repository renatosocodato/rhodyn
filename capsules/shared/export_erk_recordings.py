"""Extract the complete ERK recordings used for within-recording rankings."""

import argparse
from collections import defaultdict
import csv
from decimal import Decimal
import hashlib
from io import TextIOWrapper
from pathlib import Path
from zipfile import ZipFile

SOURCE_SHA256 = "c99308f4918d5caf9fedfbeb4d1ca6cf9855acb82fbc0cad20c0c3934d0d9d76"
DOSES = {"His": "28.6", "S1P": "650", "UK": "3.7"}
TIME_TICKS = tuple(range(5, 167, 7))


def lattice_value(text, scale):
    value = Decimal(text) * scale
    if not value.is_finite() or value != value.to_integral_value():
        raise ValueError(f"{text!r} is outside the declared decimal lattice")
    return int(value)


def original_traces(source):
    path = source / "case_studies/stage7_public_signaling/erk_gpcr_tidy_trajectories.csv"
    traces = defaultdict(list)
    with path.open(newline="") as stream:
        for row in csv.DictReader(stream):
            key = row["ligand"], row["experiment"], row["source_object"]
            traces[key].append((lattice_value(row["time"], 2), lattice_value(row["signal"], 10000)))
    return {key: sorted(samples) for key, samples in traces.items()}


def load_recordings(archive_path, source, references):
    if hashlib.sha256(archive_path.read_bytes()).hexdigest() != SOURCE_SHA256:
        raise ValueError("Figure_3.zip SHA-256 mismatch")
    frozen = original_traces(source)
    traces = defaultdict(list)
    with ZipFile(archive_path) as archive:
        for ligand, dose in DOSES.items():
            with archive.open(f"Figure_3/Data/ALL_{ligand}.csv") as stream:
                for row in csv.DictReader(TextIOWrapper(stream, encoding="utf-8")):
                    group = ligand, row["Experiment"]
                    reference = references.get(group)
                    if reference is None or row["Inhibitor"] != "DMSO":
                        continue
                    key = *group, row["Unique_Unique_Object"]
                    if reference["original"] == "TRUE":
                        if key not in frozen:
                            continue
                    elif row["Condition"] != dose:
                        continue
                    traces[key].append((lattice_value(row["Time_in_min"], 2), lattice_value(row["CN_ERK"], 10000)))
    seen = defaultdict(int)
    for key, samples in sorted(traces.items()):
        samples.sort()
        times, signals = zip(*samples)
        if times != TIME_TICKS:
            raise ValueError(f"incomplete, duplicate or off-grid observations for {key}")
        if key in frozen and samples != frozen[key]:
            raise ValueError(f"source and frozen original recording disagree for {key}")
        seen[key[:2]] += 1
        yield (*key, ",".join(map(str, times)), ",".join(map(str, signals)))
    expected = {group: int(row["cells"]) for group, row in references.items()}
    if seen != expected or not frozen.keys() <= traces.keys():
        raise ValueError(f"recording roster disagrees with the frozen reference: {dict(seen)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("rc5_source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    reference_path = Path(__file__).with_name("erk-recordings-reference.tsv")
    with reference_path.open(newline="") as stream:
        references = {(row["ligand"], row["experiment"]): row for row in csv.DictReader(stream, delimiter="\t")
                      if row["first_frame"] == "1"}
    rows = list(load_recordings(args.archive, args.rc5_source, references))
    with args.output.open("x", newline="") as stream:
        writer = csv.writer(stream, delimiter="\t", lineterminator="\n", quoting=csv.QUOTE_NONE)
        writer.writerow(("ligand", "experiment", "cell", "time_half_minutes", "signal_1e4"))
        writer.writerows(rows)


if __name__ == "__main__":
    main()
