"""Overbooking simulator.

Plays the same clinic day many times. Each replay draws who comes, how punctual they are and how long
visits last, then measures waiting, idle time and overtime for the doctor. The same random draws are
reused for every policy, so differences come from the policy and not from luck.
"""
from dataclasses import dataclass

import numpy as np

REPLAYS = 1500


@dataclass(frozen=True)
class Costs:
    idle: float = 1.0      # one minute of an idle doctor
    wait: float = 0.35     # one minute of one patient waiting
    overtime: float = 1.8  # one minute past closing


@dataclass(frozen=True)
class Slot:
    start: float                 # minutes from the start of the day
    risk: float | None           # estimated no-show probability, None when the slot is empty
    protected: bool = False      # urgent visit, already doubled, or in the past: never overbooked


class Day:
    def __init__(self, slots: list[Slot], minutes: int, extra_risk: float, replays: int = REPLAYS, seed: int = 5):
        self.slots, self.minutes, self.extra_risk, self.n = slots, minutes, extra_risk, replays
        rng = np.random.default_rng(seed)
        k = len(slots)
        self.coin = rng.random((2, replays, k))
        self.lateness = rng.normal(-3, 5, (2, replays, k))
        # Visits last about 88% of the slot on average, with a long right tail.
        self.length = minutes * 0.88 * rng.lognormal(-0.045, 0.3, (2, replays, k))
        # The doctor's session is split at long gaps such as lunch, which absorb delays.
        self.close = slots[-1].start + minutes if slots else 0

    def play(self, doubled: set[int], costs: Costs) -> dict:
        n, clock_ = self.n, np.zeros(self.n)
        wait, idle, seen = np.zeros(n), np.zeros(n), np.zeros(n)
        previous_end = 0.0
        for i, slot in enumerate(self.slots):
            if slot.start > previous_end + 1:  # a break in the schedule is not idle time
                clock_ = np.maximum(clock_, slot.start)
            previous_end = slot.start + self.minutes
            people = []
            if slot.risk is not None:
                people.append((0, slot.risk))
            if i in doubled:
                people.append((1, self.extra_risk))
            for layer, risk in people:
                shows = self.coin[layer, :, i] >= risk
                arrival = np.maximum(slot.start + self.lateness[layer, :, i], 0)
                begin = np.maximum(clock_, arrival)
                idle += np.where(shows, begin - clock_, 0)
                wait += np.where(shows, begin - np.maximum(arrival, slot.start), 0).clip(0)
                clock_ = np.where(shows, begin + self.length[layer, :, i], clock_)
                seen += shows
        idle += np.maximum(self.close - clock_, 0)
        overtime = np.maximum(clock_ - self.close, 0)
        cost = costs.idle * idle + costs.wait * wait + costs.overtime * overtime
        return {
            "extra": len(doubled), "seen": float(seen.mean()), "idle_minutes": float(idle.mean()),
            "wait_per_patient": float(wait.sum() / max(seen.sum(), 1)), "overtime_minutes": float(overtime.mean()),
            "overtime_p90": float(np.percentile(overtime, 90)), "cost": float(cost.mean()),
        }


def compare(slots: list[Slot], minutes: int, extra_risk: float, cap: int, costs: Costs = Costs(),
            replays: int = REPLAYS, seed: int = 5) -> dict:
    """Compares no overbooking, a fixed habit, and the risk-aware plan MediSlot recommends."""
    day = Day(slots, minutes, extra_risk, replays, seed)
    allowed = [i for i, s in enumerate(slots) if s.risk is not None and not s.protected]
    none = day.play(set(), costs)

    chosen: set[int] = set()
    best, curve = none, [none]
    while len(chosen) < cap:
        trials = {i: day.play(chosen | {i}, costs) for i in allowed if i not in chosen}
        if not trials:
            break
        pick = min(trials, key=lambda i: trials[i]["cost"])
        curve.append(trials[pick])
        if trials[pick]["cost"] >= best["cost"]:
            break
        chosen.add(pick)
        best = trials[pick]

    # A common habit: always double the first slots, whoever is booked in them.
    habit = day.play(set(allowed[:min(2, cap)]), costs)
    return {"policies": {"none": none, "fixed": habit, "recommended": best}, "slots": sorted(chosen),
            "curve": curve, "replays": replays}
