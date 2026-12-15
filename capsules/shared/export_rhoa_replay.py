"""Extract and pin the Raichu-RhoA inputs and R reference tables from the rc5 companion."""

import argparse
import csv
from decimal import Decimal
import hashlib
from io import TextIOWrapper
from pathlib import Path
from zipfile import ZipFile

COMPANION_SHA256 = "8f383cc7f837251584099b167a72c3c0695bf3e0993203c4982b3d48e4267fc9"
COMPANION_DIRECTORY = "RhoDyn-rc5-reproduction-20261215-verified-rankings"
SOURCE_SHA256 = "eb06518e10e639597438f269c491c7adab714cca732d601857ebf15099b2df82"
RATIO_SCALE = 10**9
PRINTED_SCALE = 10**16


def units(text, scale):
    number = Decimal(text) * scale
    if not number.is_finite() or number != number.to_integral_value():
        raise ValueError(f"{text!r} is outside the declared decimal lattice")
    return int(number)


def read_table(archive, name):
    key = f"{COMPANION_DIRECTORY}/rhoa-fret/{name}.csv"
    with archive.open(key) as stream:
        return list(csv.DictReader(TextIOWrapper(stream, encoding="utf-8")))


def source_matrix(archive):
    key = f"{COMPANION_DIRECTORY}/rhoa-fret/rhoa_source_rows.csv"
    if hashlib.sha256(archive.read(key)).hexdigest() != SOURCE_SHA256:
        raise ValueError("Archived RhoA source CSV SHA-256 mismatch")
    by_tick = {}
    for row in read_table(archive, "rhoa_source_rows"):
        tick, trace = units(row["time"], 2), int(row["trace"])
        if row["time_valid"] not in ("TRUE", "FALSE"):
            raise ValueError(f"Unknown time-valid flag at tick {tick}")
        flag, cells = by_tick.setdefault(tick, (row["time_valid"], {}))
        if flag != row["time_valid"] or trace in cells:
            raise ValueError(f"Conflicting source observations at tick {tick}, trace {trace}")
        cells[trace] = "_" if row["signal"] == "NA" else units(row["signal"], RATIO_SCALE)
    if sorted(by_tick) != list(range(-10, 91)):
        raise ValueError("RhoA source does not cover the expected half-minute grid")
    for tick, (flag, cells) in sorted(by_tick.items()):
        if sorted(cells) != list(range(1, 21)):
            raise ValueError(f"Incomplete trace roster at tick {tick}")
        yield tick, int(flag == "TRUE"), *(cells[trace] for trace in range(1, 21))


def write(output, name, columns, rows):
    with (output / name).open("x", newline="") as stream:
        writer = csv.writer(stream, delimiter="\t", lineterminator="\n", quoting=csv.QUOTE_NONE)
        writer.writerow(columns)
        writer.writerows(rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if hashlib.sha256(args.archive.read_bytes()).hexdigest() != COMPANION_SHA256:
        raise ValueError("RhoDyn reproduction archive SHA-256 mismatch")
    args.output.mkdir()
    with ZipFile(args.archive) as archive:
        write(args.output, "rhoa-source.tsv", ("tick", "valid", *range(1, 21)), source_matrix(archive))
        write(args.output, "rhoa-scores.tsv", ("window", "threshold_40", "trace", "peak_1e16", "residence_ticks"),
              ((r["window"], units(r["threshold"], 40), int(r["trace"]), units(r["peak"], PRINTED_SCALE),
                units(r["residence"], 2)) for r in read_table(archive, "rhoa_window_scores")))
        write(args.output, "rhoa-cases.tsv",
              ("window", "threshold_40", "total_ticks", "positive", "min_exchange", "max_exchange",
               "peak_lists", "residence_lists"),
              ((r["window"], units(r["threshold"], 40), units(r["total_minutes"], 2),
                *(r[k] for k in ("positive", "min_exchange", "max_exchange", "peak_tie_lists",
                                 "residence_tie_lists"))) for r in read_table(archive, "rhoa_threshold_sensitivity")))
        write(args.output, "rhoa-sensitivity.tsv",
              ("threshold_40", "radius_2000", "gap_1e18", "peak_lists", "residence_lists",
               "min_exchange", "max_exchange"),
              ((units(r["threshold"], 40), units(r["peak_score_bound"], 2000),
                units(r["peak_cutoff_gap"], 10**18),
                *(r[k] for k in ("admissible_peak_lists", "admissible_duration_lists",
                                 "min_exchange", "max_exchange")))
               for r in read_table(archive, "rhoa_peak_precision_sensitivity")))


if __name__ == "__main__":
    main()
