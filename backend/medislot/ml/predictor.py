"""Loads the trained model and explains each estimate in plain words."""
import json
from functools import lru_cache

import joblib
import pandas as pd

from ..config import get_settings
from .features import FEATURES, LABELS


class Predictor:
    def __init__(self, directory):
        self.model = joblib.load(directory / "no_show.joblib")
        self.card = json.loads((directory / "model_card.json").read_text(encoding="utf-8"))

    def band(self, p: float) -> str:
        bands = self.card["bands"]
        return "high" if p >= bands["high"] else "medium" if p >= bands["medium"] else "low"

    def predict(self, features: dict) -> dict:
        return self.predict_many([features])[0]

    def predict_many(self, visits: list[dict]) -> list[dict]:
        """Scores each visit, then again with each input set to a typical value to see what it changes."""
        if not visits:
            return []
        reference = self.card["reference"]
        rows = [row for v in visits for row in (v, *({**v, name: reference[name]} for name in FEATURES))]
        scores = self.model.predict_proba(pd.DataFrame(rows)[FEATURES])[:, 1].reshape(len(visits), -1)
        return [self._explain(float(line[0]), line[1:]) for line in scores]

    def _explain(self, p: float, others) -> dict:
        effects = sorted(({"feature": f, "label": LABELS[f], "effect": round(p - float(s), 4)}
                          for f, s in zip(FEATURES, others)), key=lambda e: -abs(e["effect"]))
        return {"risk": round(p, 4), "band": self.band(p), "version": self.card["version"],
                "factors": [e for e in effects if abs(e["effect"]) >= 0.01][:4]}


@lru_cache
def get_predictor() -> Predictor | None:
    """None until a model has been trained; bookings still work without one."""
    directory = get_settings().model_dir
    return Predictor(directory) if (directory / "no_show.joblib").exists() else None
