"""Fingerprint the fitted optional random-forest comparator from frozen rc5."""

import argparse
import hashlib
from pathlib import Path
import runpy
import struct

import numpy
import sklearn
from sklearn.ensemble import RandomForestClassifier


FEATURES = (
    "endpoint", "peak", "mean_signal", "auc_per_time", "high_fraction",
    "variance", "lag1_autocorrelation", "slope", "changepoint_delta",
)


def words(values):
    return ",".join(str(struct.unpack(">Q", struct.pack(">d", value))[0]) for value in values)


def fingerprint(source):
    if (numpy.__version__, sklearn.__version__) != ("2.3.5", "1.8.0"):
        raise ValueError("use NumPy 2.3.5 and scikit-learn 1.8.0")
    scope = runpy.run_path(str(source / "scripts/run_stage10_2_named_benchmarking.py"))
    cases = scope["synthetic_named_benchmark_cases"]()
    vectors = []
    for case in cases:
        row = scope["trajectory_features"](str(case["case_id"]), case["records"])
        vectors.append([getattr(row, field) for field in FEATURES])
    labels = [str(case["truth_call"]) for case in cases]
    digest = hashlib.sha256()
    for heldout, case in enumerate(cases):
        train = [i for i in range(len(cases)) if i != heldout]
        model = RandomForestClassifier(
            n_estimators=80, max_depth=4, random_state=102 + heldout, n_jobs=1,
        )
        model.fit([vectors[i] for i in train], [labels[i] for i in train])
        query = [vectors[heldout]]
        header = (
            case["case_id"], ",".join(model.classes_), model.predict(query)[0],
            words(model.predict_proba(query)[0]), ",".join(str(i) for i in model.apply(query)[0]),
        )
        digest.update(("\t".join(header) + "\n").encode())
        for estimator in model.estimators_:
            tree = estimator.tree_
            for i in range(tree.node_count):
                fields = (
                    tree.children_left[i], tree.children_right[i], tree.feature[i],
                    words([tree.threshold[i]]), words(tree.value[i, 0, :]),
                )
                digest.update(("\t".join(map(str, fields)) + "\n").encode())
            digest.update(b"\n")
    return digest.hexdigest()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rc5_source", type=Path)
    print(fingerprint(parser.parse_args().rc5_source))
