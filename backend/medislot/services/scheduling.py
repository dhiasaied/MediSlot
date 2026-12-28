"""Works out which slots exist and which are free."""
from dataclasses import dataclass
from datetime import date, datetime, timedelta

from sqlalchemy import select
from sqlalchemy.orm import Session

from .. import clock
from ..models import Appointment, OfferStatus, OverbookOpening, Practitioner, SlotOffer, Status


@dataclass
class SlotState:
    starts_at: datetime
    ends_at: datetime
    state: str  # free, extra, held, taken, past
    appointments: list[Appointment]

    @property
    def bookable(self) -> bool:
        return self.state in ("free", "extra")


def grid(practitioner: Practitioner, day: date) -> list[tuple[datetime, datetime]]:
    """Slots offered by the weekly schedule, minus time off."""
    step = timedelta(minutes=practitioner.slot_minutes)
    slots = []
    for rule in practitioner.rules:
        if rule.weekday != day.weekday():
            continue
        start, close = clock.at(day, rule.start_time), clock.at(day, rule.end_time)
        while start + step <= close:
            end = start + step
            if not any(off.starts_at < end and off.ends_at > start for off in practitioner.time_off):
                slots.append((start, end))
            start = end
    return sorted(slots)


def day_slots(db: Session, practitioner: Practitioner, day: date, *, for_entry: int | None = None) -> list[SlotState]:
    """for_entry lets the waiting-list patient who holds an offer see the held slot as free."""
    low, high = clock.day_bounds(day)
    booked = db.scalars(select(Appointment).where(
        Appointment.practitioner_id == practitioner.id, Appointment.starts_at >= low, Appointment.starts_at < high,
        Appointment.status != Status.cancelled)).unique().all()
    openings = set(db.scalars(select(OverbookOpening.starts_at).where(
        OverbookOpening.practitioner_id == practitioner.id, OverbookOpening.starts_at >= low,
        OverbookOpening.starts_at < high)))
    held = set(db.scalars(select(SlotOffer.starts_at).where(
        SlotOffer.practitioner_id == practitioner.id, SlotOffer.status == OfferStatus.pending,
        SlotOffer.starts_at >= low, SlotOffer.starts_at < high, SlotOffer.entry_id != (for_entry or 0))))
    now, result = clock.now(), []
    for start, end in grid(practitioner, day):
        here = [a for a in booked if a.starts_at < end and a.ends_at > start]
        regular = [a for a in here if not a.is_overbook]
        extra = [a for a in here if a.is_overbook]
        if start <= now:
            state = "past"
        elif not regular:
            state = "held" if start in held else "free"
        elif start in openings and not extra:
            state = "extra"
        else:
            state = "taken"
        result.append(SlotState(start, end, state, here))
    # Visits booked before the schedule was edited still have to be visible.
    shown = {a.id for s in result for a in s.appointments}
    result += [SlotState(a.starts_at, a.ends_at, "past" if a.starts_at <= now else "taken", [a])
               for a in booked if a.id not in shown]
    return sorted(result, key=lambda s: s.starts_at)


def find_slot(db: Session, practitioner: Practitioner, starts_at: datetime, *, for_entry: int | None = None):
    day = clock.local(starts_at).date()
    return next((s for s in day_slots(db, practitioner, day, for_entry=for_entry) if s.starts_at == starts_at), None)


def next_free(db: Session, practitioner: Practitioner, days: int = 14) -> datetime | None:
    first = clock.today()
    for offset in range(days):
        for slot in day_slots(db, practitioner, first + timedelta(days=offset)):
            if slot.bookable:
                return slot.starts_at
    return None
