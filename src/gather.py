import os
import re
import pandas as pd
import sqlite3
import matplotlib.pyplot as plt
import numpy as np
from scipy.stats import gaussian_kde
import configparser


def parse_filename(file):
    parts = file.split("_")
    data_type = parts[0]
    model_type = parts[1]
    emotion_type = parts[2]
    exposure_type = parts[3]
    validation_fold = parts[4].split(".")[0]
    return {
        "data_type": data_type,
        "model_type": model_type,
        "emotion_type": emotion_type,
        "exposure_type": exposure_type,
        "validation_fold": validation_fold,
    }


def parse_log_file(file):
    pattern = re.compile(r"^(\w.*?): (.*?)$", re.MULTILINE)
    with open(file, "r") as f:
        data = f.read()
    matches = re.findall(pattern, data)
    parsed = dict(matches)
    if not parsed:
        return {}
    if parsed["Model Type"] == "benchmark":
        parsed["metrics"] = {
            "average_accuracy": parsed["Avg Accuracy"],
            "mode_accuracy": parsed["Mode Accuracy"],
        }
    else:
        group_pattern = re.compile(r"{([^}]*)}", re.MULTILINE)
        group_matches = re.findall(group_pattern, data)
        pattern = re.compile(r"\'(.*?)\': ([\d\.]*)", re.MULTILINE)
        parsed["metrics"] = {}
        for group in group_matches:
            matches = re.findall(pattern, group)
            parsed["metrics"] = dict(matches)
    return parsed


def database_filename():
    inifile = "../microexpressions.ini"
    conf = configparser.ConfigParser()
    conf.read(inifile)
    return conf["data24"]["accuracies"]


def insert_results():
    conn = sqlite3.connect(database_filename())
    cur = conn.cursor()
    keys = [
        "data_type",
        "model_type",
        "emotion_type",
        "exposure_type",
        "validation_fold",
    ]
    for file in os.listdir("../data"):
        if file.endswith(".h5") or file.endswith(".feather"):
            print(file)
            row = parse_filename(file)
            log_file = f'{file.split(".")[0]}.log'
            parsed = parse_log_file(f"../logs/{log_file}")
            if not parsed["metrics"]:
                print(f"Failed to parse {log_file}")
                continue
            row = row | parsed["metrics"]
            cur.execute(
                f"""
                INSERT INTO results ({', '.join(row.keys())})
                VALUES ({', '.join(['?' for _ in row.keys()])})
                ON CONFLICT(data_type, model_type, emotion_type, exposure_type, validation_fold) DO
                UPDATE SET {', '.join([f'{k} = excluded.{k}' for k in row.keys() if k not in keys])}
            """,
                list(row.values()),
            )
            conn.commit()
    conn.close()


def select_results():
    conn = sqlite3.connect(database_filename())
    cur = conn.cursor()
    cur.execute("SELECT * FROM results")
    results = cur.fetchall()
    columns = [d[0] for d in cur.description]
    results = pd.DataFrame(results, columns=columns)
    conn.close()
    return results


def exposure_accuracy_density(
    ax,
    global_xmin,
    global_xmax,
    results,
    data_type,
    emotion_type,
    model_type,
    exposure_type,
):
    if data_type == "choices":
        metric = (
            "average_accuracy" if model_type == "benchmark" else "categorical_accuracy"
        )
    elif data_type == "preferences":
        metric = "average_accuracy" if model_type == "benchmark" else "binary_accuracy"
    else:
        raise ValueError(f"Unknown data type: {data_type}")
    colors = {"all": "red", "picture": "blue", "video": "green"}
    styles = {"all": "-", "picture": "--", "video": "-."}
    roolback = False
    if model_type == "benchmark" and emotion_type == "synthetic":
        roolback = True
        emotion_type = "core"
    data = results[
        (results["data_type"] == data_type)
        & (results["model_type"] == model_type)
        & (results["emotion_type"] == emotion_type)
        & (results["exposure_type"] == exposure_type)
    ]
    if roolback:
        emotion_type = "synthetic"
    xmin = data[metric].min()
    if xmin < global_xmin:
        global_xmin = xmin
    xmax = data[metric].max()
    if xmax > global_xmax:
        global_xmax = xmax
    xrange = xmax - xmin
    xs = np.linspace(xmin - 0.1 * xrange, xmax + 0.1 * xrange, 100)
    if not data.empty:
        density = gaussian_kde(data[metric])
        ax.plot(
            xs,
            density(xs),
            label=exposure_type,
            color=colors[exposure_type],
            linestyle=styles[exposure_type],
        )
        avg = data[metric].mean()
        davg = density(avg)[0]
        ax.plot(
            [avg, avg],
            [0, davg],
            color=colors[exposure_type],
            linestyle=":",
            label="_nolegend_",
        )
    return ax, global_xmin, global_xmax


def exposure_accuracy_densities(data_type, emotion_types=None):
    results = select_results()
    model_types = {"benchmark": "Baseline", "dense": "SR", "rnn": "ME"}
    exposure_types = results["exposure_type"].unique()
    if not emotion_types:
        emotion_types = results["emotion_type"].unique()
    fig, axes = plt.subplots(3, len(emotion_types))

    def get_ax(r, c):
        if len(emotion_types) > 1:
            return axes[r, c]
        return axes[r]

    x, y = 0, 0
    if data_type == "choices":
        x, y = 0.08, 0.8
    elif data_type == "preferences":
        x, y = 0.92, 0.8
    for key, title in model_types.items():
        r = list(model_types.keys()).index(key)
        get_ax(r, 0).set_title(title, x=x, y=y)
    global_xmin = 1
    global_xmax = 0
    for c, emotion_type in enumerate(emotion_types):
        if len(emotion_types) > 1:
            axes[0, c].set_title(emotion_type.capitalize())
        for model_type, model_name in model_types.items():
            r = list(model_types.keys()).index(model_type)
            for exposure_type in exposure_types:
                ax = get_ax(r, c)
                ax, global_xmin, global_xmax = exposure_accuracy_density(
                    ax,
                    global_xmin,
                    global_xmax,
                    results,
                    data_type,
                    emotion_type,
                    model_type,
                    exposure_type,
                )
    for r in range(3):
        for c in range(2):
            get_ax(r, c).set_xlim(
                global_xmin - 0.1 * (global_xmax - global_xmin),
                global_xmax + 0.1 * (global_xmax - global_xmin),
            )
    legend_labels = {"all": "All", "picture": "Poster", "video": "Video"}
    fig.legend(
        [legend_labels[e] for e in exposure_types],
        loc="upper center",
        ncol=3,
        title="Exposure Type",
    )
    return fig


def model_accuracy_density(
    ax,
    global_xmin,
    global_xmax,
    results,
    data_type,
    emotion_type,
    model_type,
    exposure_type,
):
    colors = {"rnn": "green", "dense": "blue", "benchmark": "red"}
    styles = {"rnn": "-", "dense": "--", "benchmark": "-."}
    if data_type == "choices":
        if model_type == "benchmark":
            metric = "average_accuracy"
        else:
            metric = "categorical_accuracy"
    elif data_type == "preferences":
        metric = "average_accuracy" if model_type == "benchmark" else "binary_accuracy"
    else:
        raise ValueError(f"Unknown data type: {data_type}")
    rollback = False
    if model_type == "benchmark" and emotion_type == "synthetic":
        rollback = True
        emotion_type = "core"
    data = results[
        (results["data_type"] == data_type)
        & (results["model_type"] == model_type)
        & (results["emotion_type"] == emotion_type)
        & (results["exposure_type"] == exposure_type)
    ]
    if rollback:
        emotion_type = "synthetic"
    if not data.empty:
        xmin = data[metric].min()
        if xmin < global_xmin:
            global_xmin = xmin
        xmax = data[metric].max()
        if xmax > global_xmax:
            global_xmax = xmax
        xrange = xmax - xmin
        xs = np.linspace(xmin - 0.1 * xrange, xmax + 0.1 * xrange, 100)
        density = gaussian_kde(data[metric])
        ax.plot(
            xs,
            density(xs),
            label=model_type,
            color=colors[model_type],
            linestyle=styles[model_type],
        )
        avg = data[metric].mean()
        davg = density(avg)[0]
        ax.plot(
            [avg, avg],
            [0, davg],
            color=colors[model_type],
            linestyle=":",
            label="_nolegend_",
        )

    return ax, global_xmin, global_xmax


def model_accuracy_densities(data_type, emotion_types=None):
    results = select_results()
    model_types = {"benchmark": "Baseline", "dense": "SR", "rnn": "ME"}
    if not emotion_types:
        emotion_types = results["emotion_type"].unique()
    exposure_types = results["exposure_type"].unique()
    fig, axes = plt.subplots(3, len(emotion_types))

    def get_ax(r, c):
        if len(emotion_types) > 1:
            return axes[r, c]
        return axes[r]

    x, y = 0, 0
    if data_type == "choices":
        x, y = 0.08, 0.8
    elif data_type == "preferences":
        x, y = 0.92, 0.8
    titles = {"all": "All", "picture": "Poster", "video": "Video"}
    for r in range(len(exposure_types)):
        get_ax(r, 0).set_title(titles[exposure_types[r]], x=x, y=y)
    global_xmin = 1
    global_xmax = 0
    for c, emotion_type in enumerate(emotion_types):
        for r, exposure_type in enumerate(exposure_types):
            for model_type in model_types.keys():
                ax = get_ax(r, c)
                ax, global_xmin, global_xmax = model_accuracy_density(
                    ax,
                    global_xmin,
                    global_xmax,
                    results,
                    data_type,
                    emotion_type,
                    model_type,
                    exposure_type,
                )
    for r in range(3):
        for c in range(2):
            get_ax(r, c).set_xlim(
                global_xmin - 0.1 * (global_xmax - global_xmin),
                global_xmax + 0.1 * (global_xmax - global_xmin),
            )
    fig.legend(
        [m for m in model_types.values()],
        loc="upper center",
        ncol=3,
        title="Model Type",
    )
    return fig


def exposure_accuracy_statistics():
    results = select_results()
    statistics = results.copy()
    statistics["accuracy"] = 0.0
    for index, row in statistics.iterrows():
        if row["model_type"] == "benchmark":
            statistics.at[index, "accuracy"] = row["average_accuracy"]
        elif row["data_type"] == "choices":
            statistics.at[index, "accuracy"] = row["categorical_accuracy"]
        else:
            statistics.at[index, "accuracy"] = row["binary_accuracy"]
    statistics = statistics.groupby(
        ["data_type", "model_type", "emotion_type", "exposure_type"]
    ).agg({"accuracy": ["mean", "std", "min", "max"]})
    statistics["accuracy"] = statistics["accuracy"].apply(lambda x: round(x, 4) * 100)

    def summary_means(data_type):
        stats = pd.DataFrame(
            {
                "Sample": ["All", "Poster", "Video"],
                "Baseline": statistics.loc[(data_type, "benchmark", "core")][
                    ("accuracy", "mean")
                ].values,
                "SR": statistics.loc[(data_type, "dense", "core")][
                    ("accuracy", "mean")
                ].values,
                "ME": statistics.loc[(data_type, "rnn", "core")][
                    ("accuracy", "mean")
                ].values,
            }
        )
        stats["ME-SR"] = stats["ME"] - stats["SR"]
        stats["SR-Baseline"] = stats["SR"] - stats["Baseline"]
        stats["ME-Baseline"] = stats["ME"] - stats["Baseline"]

        return stats

    multinomial = summary_means("choices")
    binomial = summary_means("preferences")

    return {"multinomial": multinomial, "binomial": binomial}


def diff_p_values(data_type, model_type1, model_type2, emotion_type):
    results = select_results()
    statistics = results.copy()
    statistics["accuracy"] = 0.0
    for index, row in statistics.iterrows():
        if row["model_type"] == "benchmark":
            statistics.at[index, "accuracy"] = row["average_accuracy"]
        elif row["data_type"] == "choices":
            statistics.at[index, "accuracy"] = row["categorical_accuracy"]
        else:
            statistics.at[index, "accuracy"] = row["binary_accuracy"]
    left = statistics[
        (statistics["data_type"] == data_type)
        & (statistics["model_type"] == model_type1)
        & (statistics["emotion_type"] == emotion_type)
    ]
    nrows = left.shape[0]
    left = left.groupby("exposure_type").agg({"accuracy": ["mean", "var"]})
    right = (
        statistics[
            (statistics["data_type"] == data_type)
            & (statistics["model_type"] == model_type2)
            & (statistics["emotion_type"] == emotion_type)
        ]
        .groupby("exposure_type")
        .agg({"accuracy": ["mean", "var"]})
    )
    diff = left["accuracy"]["mean"] - right["accuracy"]["mean"]
    var = left["accuracy"]["var"] + right["accuracy"]["var"]
    t = diff / np.sqrt(var) * np.sqrt(nrows / 3)
    # two sided p value using normal distribution
    from scipy.stats import norm

    p = 2 * (1 - norm.cdf(abs(t)))
    p = [round(v, 4) for v in p]

    return p
