"""Convert the three pinned, row-aligned MCF10A workbooks without scoring cells."""

import argparse
import csv
import hashlib
from pathlib import Path
import re
import struct
from zipfile import ZipFile

from lxml import etree
import numpy as np
from openpyxl import load_workbook

WORKBOOK_SHA256 = {
    "df_erk_MCF10A.xlsx": "86459c2beaf6515ed32e760bdd7d1c16b4593eebea1c509b1cc0e1b603bf44e0",
    "df_ETGs_MCF10A.xlsx": "d8f15f66f9080e09f5d9a42a83aa7a79451a61f47da828b0ac749767425ddab4",
    "df_tx_MCF10A.xlsx": "b7930748c5544bfe3bd8508fb15676d77f761175b4737f7056c1b4ba28cd7eee",
}
NS = "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}"
CELL = NS + "c"
VALUE = NS + "v"


def xlsx_rows(path):
    book = load_workbook(path, read_only=True, data_only=True)
    try:
        yield from book.active.values
    finally:
        book.close()


def frames(path, row_count):
    grid = np.full((row_count, 190), np.nan, dtype="<f8")
    ledger = set()
    column_indices = {}
    pattern = re.compile(r"[A-Z]+")
    with ZipFile(path) as book, book.open("xl/worksheets/sheet1.xml") as sheet:
        for _, row in etree.iterparse(sheet, events=("end",), tag=NS + "row", no_network=True,
                                      resolve_entities=False):
            index = int(row.get("r")) - 2
            if index >= 0:
                if index >= row_count or index in ledger:
                    raise ValueError(f"Unmatched or duplicate EKAR worksheet row: {index + 2}")
                ledger.add(index)
                for cell in row.iterchildren(CELL):
                    value = cell.findtext(VALUE)
                    if value is None or cell.get("t", "n") != "n":
                        continue
                    column = pattern.match(cell.get("r")).group()
                    if column not in column_indices:
                        offset = 0
                        for letter in column:
                            offset = offset * 26 + ord(letter) - 64
                        column_indices[column] = offset - 1
                    grid[index, column_indices[column]] = float(value)
            row.clear()
            while row.getprevious() is not None:
                del row.getparent()[0]
    return grid


def export(source, output):
    for name, expected in WORKBOOK_SHA256.items():
        with (source / name).open("rb") as stream:
            if hashlib.file_digest(stream, "sha256").hexdigest() != expected:
                raise ValueError(f"Unexpected workbook digest: {name}")
    metadata = iter(xlsx_rows(source / "df_tx_MCF10A.xlsx"))
    if next(metadata) != ("Treatment", "Well of Origin", "Replicate"):
        raise ValueError("Unexpected MCF10A metadata columns")
    meta = list(metadata)
    outcomes = iter(xlsx_rows(source / "df_ETGs_MCF10A.xlsx"))
    endpoint = next(outcomes).index("FRA1_nuc")
    measurements = [row[endpoint] for row in outcomes]
    if len(meta) != len(measurements) or len(meta) != 71459:
        raise ValueError("Source workbook row counts are not aligned")

    output.mkdir()
    with (output / "cells.tsv").open("x", newline="") as stream:
        writer = csv.writer(stream, delimiter="\t", lineterminator="\n", quoting=csv.QUOTE_NONE)
        writer.writerow(("row", "plate", "well", "treatment", "fra1"))
        for index, ((treatment, well, plate), fra1) in enumerate(zip(meta, measurements), start=1):
            writer.writerow((index, plate, well, treatment, "" if fra1 is None else repr(float(fra1))))
    frames(source / "df_erk_MCF10A.xlsx", len(meta)).tofile(output / "erk.f64le")


def export_reference(path, output):
    if hashlib.sha256(path.read_bytes()).hexdigest() != "5e165b1b4b6745065554d519201d81c195e6e016324b3609742860c7d64ef85f":
        raise ValueError("Archived Fra-1 well table SHA-256 mismatch")
    discrete = ("paired_cells", "shortlist_size", "residence_tie_count", "residence_slots_from_tie",
                "reference_tie_count", "reference_slots_from_tie", "minimum_exchanges", "maximum_exchanges")
    continuous = ("difference", "difference_low", "difference_high")
    identity = ("plate", "well", "condition", "reference")
    with path.open(newline="") as stream, output.open("x", newline="") as target:
        writer = csv.writer(target, delimiter="\t", lineterminator="\n", quoting=csv.QUOTE_NONE)
        writer.writerow((*identity, *discrete, *(metric + "_word" for metric in continuous)))
        for row in csv.DictReader(stream):
            words = [int.from_bytes(struct.pack(">d", float(row[field])), "big") for field in continuous]
            writer.writerow((*(row[field] for field in (*identity, *discrete)), *words))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbooks", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--reference", type=Path, help="Archived FRA1_WELLS.csv for the Lean comparison")
    args = parser.parse_args()
    export(args.workbooks, args.output)
    if args.reference is not None:
        export_reference(args.reference, args.output / "reference.tsv")
