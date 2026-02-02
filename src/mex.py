import sys
import os
from pathlib import Path
import re
import numpy as np
import json
import sqlite3

import generators
import fit

os.chdir("../")

args = {k: v for k, v in [a.split("=") for a in sys.argv[1:]]}


def maybe_get_arg(name, default=None):
    if name in args.keys():
        val = args[name]
        if isinstance(default, int):
            return int(val)
        elif isinstance(default, float):
            return float(val)
        elif isinstance(default, str):
            return val
        else:
            raise ValueError(f"Unhandled type {type(name)} for {name}")

    return default


reader = maybe_get_arg("reader", "noldus")
survey_variable_type = maybe_get_arg("survey_variable_type", "product")
emotion_type = maybe_get_arg("emotion_type", "core")
exposure_type = maybe_get_arg("exposure_type", "all")
model_type = maybe_get_arg("model_type", "benchmark")
execution_mode = maybe_get_arg("execution_mode", "estimation")
data_type = maybe_get_arg("data_type", "preferences")

test_share = maybe_get_arg("test_share", 0.2)
valid_share = maybe_get_arg("valid_share", 0.4)
seq_length = maybe_get_arg("seq_length", 25)

validation_fold = maybe_get_arg("validation_fold", 0)

seed = maybe_get_arg("seed", 42)
generators.set_rng_seed(seed)

conn = sqlite3.connect("out/results.db")
c = conn.cursor()

c.execute("""
CREATE TABLE IF NOT EXISTS results(
data_type TEXT, model_type TEXT, emotion_type TEXT, exposure_type TEXT, validation_fold INTEGER,
loss REAL,
binary_accuracy REAL, categorical_accuracy REAL, average_accuracy REAL, mode_accuracy REAL,
auc REAL, precision REAL, recall REAL,
PRIMARY KEY (data_type, model_type, emotion_type, exposure_type, validation_fold))
""")

conn.commit()
conn.close()


print(
    f"\nSeed: {seed}\nReader: {reader}\nData Type: {data_type}\n"
    f"Survey Variable Type: {survey_variable_type}\n"
    f"Emotion Type: {emotion_type}\nExposure Type: {exposure_type}\nModel Type: {model_type}\n"
    f"Test Share: {test_share}\nValidation Share: {valid_share}\nSequence Length: {seq_length}\n"
    f"Validation Fold: {validation_fold}"
)

if execution_mode == "estimation":
    test_participants, train_participants, valid_participants = (
        generators.participant_samples(exposure_type, test_share, valid_share)
    )

    print(
        f"Train Participants: {train_participants}\n"
        f"Validation Participants: {valid_participants}\n"
        f"Test Participants: {test_participants}"
    )

    test_gen, train_gen, valid_gen = generators.make_generators(
        data_type,
        model_type,
        reader,
        survey_variable_type,
        emotion_type,
        exposure_type,
        seq_length,
        test_participants,
        train_participants,
        valid_participants,
    )

    model = fit.train_model(test_gen, train_gen, valid_gen, validation_fold)
elif execution_mode == "consolidation":
    model_files = sorted(
        [
            f
            for f in os.listdir("models/")
            if f"{data_type}_{model_type}_{emotion_type}_{exposure_type}" in f
        ]
    )
    log_files = sorted(
        [
            f
            for f in os.listdir("logs/")
            if f"{data_type}_{model_type}_{emotion_type}_{exposure_type}" in f
        ]
    )

    metrics = {}
    for i, mf in enumerate(model_files):
        model_fold = re.search(r".*_(\d+)\.", mf).group(1)
        log_fold = re.search(r".*_(\d+).log", log_files[i]).group(1)
        assert (
            model_fold == log_fold
        ), f"Model fold ({model_fold}) != Log fold ({log_fold})"
        with open(f"logs/{log_files[i]}", "r") as lf:
            log_content = lf.readlines()

            test_participants = [ln for ln in log_content if "Test Participants" in ln]
            test_participants = eval(
                re.search(r"Test Participants: (\[.*\])", test_participants[0]).group(1)
            )
            train_participants = [
                ln for ln in log_content if "Train Participants" in ln
            ]
            train_participants = eval(
                re.search(r"Train Participants: (\[.*\])", train_participants[0]).group(
                    1
                )
            )
            valid_participants = [
                ln for ln in log_content if "Validation Participants" in ln
            ]
            valid_participants = eval(
                re.search(
                    r"Validation Participants: (\[.*\])", valid_participants[0]
                ).group(1)
            )

            test_gen, train_gen, valid_gen = generators.make_generators(
                data_type,
                model_type,
                reader,
                survey_variable_type,
                emotion_type,
                exposure_type,
                seq_length,
                test_participants,
                train_participants,
                valid_participants,
            )

            model_fold = int(model_fold)
            test_results = fit.test_model(test_gen, model_fold)
            if model_type == "benchmark":
                avg_accuracy = np.inner(
                    test_results["Test Frequency"], test_results["Train Frequency"]
                )
                mode_accuracy = test_results["Test Frequency"][
                    test_results["Train Frequency"].idxmax()
                ]
                metrics[i] = {
                    "probabilities": test_results,
                    "average_accuracy": avg_accuracy,
                    "mode_accuracy": mode_accuracy,
                }
            else:
                metrics[i] = test_results
    stats = {}
    for key in next(iter(metrics.values())).keys():
        if key == "probabilities":
            continue
        stats[key] = {
            "nobs": len(metrics),
            "p5": np.percentile([m[key] for m in metrics.values()], 5),
            "mean": np.mean([m[key] for m in metrics.values()]),
            "median": np.median([m[key] for m in metrics.values()]),
            "p95": np.percentile([m[key] for m in metrics.values()], 95),
            "std": np.std([m[key] for m in metrics.values()]),
        }
    print(json.dumps(stats, indent=2))
