"""Trains the no-show model on synthetic data and records every run in MLflow.

    python -m medislot.ml.train
"""
import argparse
import json
from datetime import UTC, datetime

import joblib
import numpy as np
from sklearn.calibration import calibration_curve
from sklearn.compose import ColumnTransformer
from sklearn.dummy import DummyClassifier
from sklearn.ensemble import HistGradientBoostingClassifier
from sklearn.inspection import permutation_importance
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import (
    average_precision_score,
    brier_score_loss,
    log_loss,
    precision_score,
    recall_score,
    roc_auc_score,
)
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import FunctionTransformer, OneHotEncoder, StandardScaler

from ..config import get_settings
from .features import CATEGORICAL, FEATURES, LABELS, NUMERIC
from .synthetic import VISIT_TYPES, generate

BANDS = {"medium": 0.15, "high": 0.30}
LOGGED = ["lead_days", "distance_km", "days_since_last", "prior_visits"]


def candidates(seed: int) -> dict:
    onehot = OneHotEncoder(categories=[VISIT_TYPES], handle_unknown="ignore", sparse_output=False)
    log = Pipeline([("log", FunctionTransformer(np.log1p, feature_names_out="one-to-one")),
                    ("scale", StandardScaler())])
    plain = [f for f in NUMERIC if f not in LOGGED + ["hour", "weekday"]]
    buckets = OneHotEncoder(handle_unknown="ignore", sparse_output=False)
    linear = ColumnTransformer([("log", log, LOGGED), ("num", StandardScaler(), plain),
                                ("time", buckets, ["hour", "weekday"]), ("cat", onehot, CATEGORICAL)])
    trees = ColumnTransformer([("num", "passthrough", NUMERIC), ("cat", onehot, CATEGORICAL)])
    return {
        "baseline_rate": (DummyClassifier(strategy="prior"), {}),
        "logistic_regression": (Pipeline([("prepare", linear), ("model", LogisticRegression(C=0.5, max_iter=2000))]),
                                {"C": 0.5}),
        "gradient_boosting": (
            Pipeline([("prepare", trees), ("model", HistGradientBoostingClassifier(
                learning_rate=0.05, max_iter=180, max_leaf_nodes=12, min_samples_leaf=60, l2_regularization=2.0,
                random_state=seed))]),
            {"learning_rate": 0.05, "max_iter": 180, "max_leaf_nodes": 12, "min_samples_leaf": 60}),
    }


def measure(y, p) -> dict:
    flagged = p >= BANDS["high"]
    return {
        "roc_auc": roc_auc_score(y, p), "pr_auc": average_precision_score(y, p),
        "brier": brier_score_loss(y, p), "log_loss": log_loss(y, p),
        "high_band_precision": precision_score(y, flagged, zero_division=0),
        "high_band_recall": recall_score(y, flagged, zero_division=0),
    }


def train(patients: int = 3500, seed: int = 11, track: bool = True) -> dict:
    data = generate(patients=patients, seed=seed)
    # Split by time: the model is always judged on visits that happen after the ones it learned from.
    a, b = int(len(data) * 0.7), int(len(data) * 0.85)
    parts = {"train": data[:a], "validation": data[a:b], "test": data[b:]}
    settings = get_settings()
    settings.model_dir.mkdir(parents=True, exist_ok=True)

    mlflow = None
    if track:
        import mlflow
        mlflow.set_tracking_uri(settings.mlflow_tracking_uri)
        if mlflow.get_experiment_by_name("medislot-no-show") is None:
            mlflow.create_experiment("medislot-no-show", artifact_location=(settings.model_dir / "mlruns").as_uri())
        mlflow.set_experiment("medislot-no-show")

    results = {}
    for name, (model, params) in candidates(seed).items():
        model.fit(parts["train"][FEATURES], parts["train"]["no_show"])
        scores = measure(parts["validation"]["no_show"], model.predict_proba(parts["validation"][FEATURES])[:, 1])
        results[name] = dict(model=model, params=params, validation=scores)
        if mlflow:
            with mlflow.start_run(run_name=name) as run:
                mlflow.log_params({"model": name, "seed": seed, "patients": patients, "train_rows": a, **params})
                mlflow.log_metrics({f"validation_{k}": v for k, v in scores.items()})
                mlflow.set_tag("data", "synthetic")
                results[name]["run_id"] = run.info.run_id

    winner = min(results, key=lambda n: results[n]["validation"]["log_loss"])
    model, test = results[winner]["model"], parts["test"]
    p = model.predict_proba(test[FEATURES])[:, 1]
    test_scores = measure(test["no_show"], p)
    observed, predicted = calibration_curve(test["no_show"], p, n_bins=8, strategy="quantile")
    importance = permutation_importance(model, test[FEATURES], test["no_show"], scoring="neg_log_loss", n_repeats=4,
                                        random_state=seed)
    version = datetime.now(UTC).strftime("%Y%m%d-%H%M")
    train_x = parts["train"][FEATURES]
    card = {
        "version": version, "algorithm": winner, "trained_at": datetime.now(UTC).isoformat(),
        "data": "synthetic", "rows": {k: len(v) for k, v in parts.items()},
        "base_rate": float(data["no_show"].mean()), "bands": BANDS, "test": test_scores,
        "candidates": [{"name": n, "selected": n == winner, **r["validation"]} for n, r in results.items()],
        "calibration": [{"predicted": float(x), "observed": float(y)} for x, y in zip(predicted, observed)],
        "importance": sorted(({"feature": f, "label": LABELS[f], "value": float(v)}
                              for f, v in zip(FEATURES, importance.importances_mean)), key=lambda i: -i["value"]),
        "reference": {**{f: float(train_x[f].median()) for f in NUMERIC}, "visit_type": "follow_up"},
        "mlflow_run_id": results[winner].get("run_id"),
    }
    joblib.dump(model, settings.model_dir / "no_show.joblib")
    (settings.model_dir / "model_card.json").write_text(json.dumps(card, indent=2), encoding="utf-8")
    if mlflow:
        with mlflow.start_run(run_id=results[winner]["run_id"]):
            mlflow.log_metrics({f"test_{k}": v for k, v in test_scores.items()})
            mlflow.set_tag("selected", "true")
            mlflow.log_artifact(str(settings.model_dir / "model_card.json"))
            mlflow.log_artifact(str(settings.model_dir / "no_show.joblib"), "model")
    return card


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--patients", type=int, default=3500)
    parser.add_argument("--seed", type=int, default=11)
    parser.add_argument("--no-mlflow", action="store_true")
    args = parser.parse_args()
    card = train(args.patients, args.seed, not args.no_mlflow)
    print(json.dumps({k: card[k] for k in ("version", "algorithm", "rows", "base_rate", "test", "candidates")}, indent=2))
