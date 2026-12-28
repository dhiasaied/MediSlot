"""Synthetic attendance history. No real patient is involved: every number comes from a seeded generator.

Each fictional patient has a hidden tendency to miss visits. The model never sees it and can only
infer it from the visit history, which is what makes the learning task realistic.
"""
from datetime import datetime, timedelta

import numpy as np
import pandas as pd

VISIT_TYPES = ["first_visit", "follow_up", "check_up", "procedure"]


def sigmoid(x):
    return 1 / (1 + np.exp(-x))


def true_probability(*, tendency, lead_days, hour, weekday, age, distance_km, is_new, reschedules,
                     reminders_enabled, visit_type) -> float:
    """The generator's own rule. Used only to draw outcomes, never shown to the model."""
    score = -2.35 + tendency
    score += 0.42 * np.log1p(lead_days) - 0.35
    score += 0.35 if hour < 9 else (0.18 if hour >= 16 else 0.0)
    score += 0.22 if weekday in (0, 4) else 0.0
    score += 0.45 if 18 <= age <= 30 else (-0.35 if age >= 62 else 0.0)
    score += 0.022 * min(distance_km, 45)
    score += 0.38 if is_new else 0.0
    score += 0.28 * min(reschedules, 3)
    score -= 0.55 if reminders_enabled else 0.0
    score -= 0.6 if visit_type == "procedure" else 0.0
    return float(sigmoid(score))


def generate(patients: int = 3500, months: int = 20, seed: int = 11) -> pd.DataFrame:
    rng = np.random.default_rng(seed)
    start = datetime(2025, 1, 6)
    rows = []
    for pid in range(patients):
        tendency = rng.normal(0, 0.95)
        age0 = float(np.clip(rng.gamma(5.2, 8.2), 1, 92))
        distance = float(np.clip(rng.lognormal(1.7, 0.8), 0.3, 80))
        reminders = bool(rng.random() < 0.86)
        day = float(rng.uniform(0, 200))
        visits, missed, last_day = 0, 0, None
        while day < months * 30:
            lead = float(np.clip(rng.gamma(1.4, 8.5), 0, 90))
            when = start + timedelta(days=int(day))
            if when.weekday() == 6:
                when += timedelta(days=1)
            hour = int(rng.choice(range(8, 18), p=[.1, .13, .14, .12, .06, .05, .1, .11, .11, .08]))
            kind = "first_visit" if visits == 0 else str(rng.choice(VISIT_TYPES[1:], p=[.55, .3, .15]))
            moves = int(rng.choice([0, 1, 2, 3], p=[.82, .13, .04, .01]))
            row = dict(lead_days=lead, hour=hour, weekday=when.weekday(), age=age0 + day / 365,
                       distance_km=distance, prior_visits=visits, prior_no_show_rate=smoothed_rate(missed, visits),
                       days_since_last=min(day - last_day, 730) if last_day is not None else 730,
                       is_new=int(visits == 0), reschedules=moves, reminders_enabled=int(reminders), visit_type=kind)
            p = true_probability(tendency=tendency, lead_days=lead, hour=hour, weekday=when.weekday(),
                                 age=row["age"], distance_km=distance, is_new=visits == 0, reschedules=moves,
                                 reminders_enabled=reminders, visit_type=kind)
            outcome = int(rng.random() < p)
            rows.append(dict(row, patient=pid, date=when, no_show=outcome))
            visits, missed, last_day = visits + 1, missed + outcome, day
            day += float(rng.gamma(2.0, 32)) + 4
    return pd.DataFrame(rows).sort_values("date", kind="stable").reset_index(drop=True)


def smoothed_rate(missed: int, visits: int, prior: float = 0.18, weight: float = 3.0) -> float:
    """Shrinks short histories toward the average, so one missed visit does not label anybody."""
    return (missed + prior * weight) / (visits + weight)
