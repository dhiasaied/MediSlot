"""Waiting-list agent.

When a slot opens it looks for the people who asked for one, ranks them, and offers the slot to the best
match. A refusal or a timeout sends it on to the next person until the slot is filled or nobody is left.
The no-show estimate is deliberately not part of the ranking: it must never cost somebody a place.
"""
import logging
from datetime import datetime, timedelta

from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from .. import clock
from ..models import (
    OPEN,
    AgentRun,
    Appointment,
    ClinicSettings,
    EntryStatus,
    OfferStatus,
    Practitioner,
    SlotOffer,
    User,
    WaitlistEntry,
)
from ..services import audit, booking, scheduling
from . import reminders

log = logging.getLogger("medislot.waitlist")
AUTO_BOOK_NOTICE = timedelta(hours=24)  # never move somebody's day around at the last minute without asking


def _fits(entry: WaitlistEntry, practitioner: Practitioner, start: datetime) -> str | None:
    """Returns why the slot does not suit this person, or None when it does."""
    moment = clock.local(start)
    if entry.specialty_id != practitioner.specialty_id:
        return "another specialty"
    if entry.practitioner_id and entry.practitioner_id != practitioner.id:
        return "asked for another practitioner"
    if not entry.earliest <= moment.date() <= entry.latest:
        return "outside the requested dates"
    if entry.day_part == "morning" and moment.hour >= 12 or entry.day_part == "afternoon" and moment.hour < 12:
        return f"asked for the {entry.day_part}"
    return None


def _score(entry: WaitlistEntry, practitioner: Practitioner) -> float:
    waited = (clock.now() - entry.created_at).total_seconds() / 86400
    return round(entry.priority * 40 + min(waited, 30) * 2 + (8 if entry.practitioner_id == practitioner.id else 0), 2)


def fill(db: Session, practitioner_id: int, starts_at: datetime, trigger: str) -> SlotOffer | Appointment | None:
    steps = []

    def note(step: str, text: str) -> None:
        steps.append({"step": step, "text": text})

    practitioner = db.get(Practitioner, practitioner_id)
    result, outcome = None, "No suitable patient is waiting"
    slot = scheduling.find_slot(db, practitioner, starts_at) if practitioner and practitioner.is_active else None
    if slot is None or slot.state != "free":
        note("observe", "The slot is no longer free")
        outcome = "Nothing to do"
    else:
        entries = db.scalars(select(WaitlistEntry).where(
            WaitlistEntry.status == EntryStatus.waiting, WaitlistEntry.specialty_id == practitioner.specialty_id)
            .with_for_update(of=WaitlistEntry, skip_locked=True)).all()
        asked = set(db.scalars(select(SlotOffer.entry_id).where(
            SlotOffer.practitioner_id == practitioner_id, SlotOffer.starts_at == starts_at)))
        note("observe", f"{len(entries)} people are waiting for {practitioner.specialty.name}")
        ranked = []
        for entry in entries:
            reason = "already asked about this slot" if entry.id in asked else _fits(entry, practitioner, starts_at)
            if reason is None and booking._busy(db, entry.patient_id, slot.starts_at, slot.ends_at):
                reason = "has another visit at that time"
            if reason:
                note("check", f"Request #{entry.id} skipped: {reason}")
            else:
                ranked.append((_score(entry, practitioner), entry))
        ranked.sort(key=lambda r: (-r[0], r[1].created_at))
        if ranked:
            score, entry = ranked[0]
            note("decide", f"Request #{entry.id} ranks first of {len(ranked)} (score {score:g})")
            if entry.auto_book and starts_at - clock.now() >= AUTO_BOOK_NOTICE:
                result = _fulfil(db, entry, practitioner, starts_at)
                note("act", f"Booked visit #{result.id}: this person allows automatic booking")
                outcome = "Slot filled automatically"
            else:
                result = _offer(db, entry, practitioner, slot, score)
                note("act", f"Sent offer #{result.id}, open until {clock.local(result.expires_at):%H:%M}")
                outcome = "Offer sent"
        else:
            note("decide", "Leave the slot open for normal booking")
    db.add(AgentRun(agent="waitlist", trigger=trigger, outcome=outcome, steps=steps))
    db.flush()
    return result


def fill_after(db: Session, freed: tuple[int, datetime] | None, trigger: str) -> None:
    """Runs the agent once a change is saved. If somebody takes the slot meanwhile, that change still stands."""
    if freed is None:
        return
    try:
        fill(db, *freed, trigger=trigger)
        db.commit()
    except (HTTPException, IntegrityError):
        db.rollback()
        log.info("The slot was taken while the agent was working on it")


def _offer(db: Session, entry: WaitlistEntry, practitioner: Practitioner, slot, score: float) -> SlotOffer:
    settings = db.scalar(select(ClinicSettings))
    now = clock.now()
    # Never leave an offer open until the last minute: the next person needs time to answer too.
    window = min(timedelta(minutes=settings.offer_minutes), max((slot.starts_at - now) / 3, timedelta(minutes=5)))
    offer = SlotOffer(entry=entry, practitioner=practitioner, starts_at=slot.starts_at, ends_at=slot.ends_at,
                      score=score, expires_at=now + window, status=OfferStatus.pending)
    db.add(offer)
    entry.status = EntryStatus.offered
    db.flush()
    start = clock.local(slot.starts_at)
    reminders.notify(db, entry.patient.user_id, "offer", "An earlier time just opened",
                     f"{practitioner.full_name}, {start:%A} {start.day} {start:%B} at {start:%H:%M}. "
                     f"We are holding it for you until {clock.local(offer.expires_at):%H:%M}.")
    return offer


def _fulfil(db: Session, entry: WaitlistEntry, practitioner: Practitioner, starts_at: datetime,
            actor: User | None = None) -> Appointment:
    old = db.get(Appointment, entry.appointment_id) if entry.appointment_id else None
    moving = old is not None and old.status in OPEN and old.starts_at > clock.now()
    appointment = booking.book(db, patient=entry.patient, practitioner=practitioner, starts_at=starts_at,
                               visit_type=old.visit_type if moving else "follow_up", actor=actor, source="waitlist",
                               for_entry=entry.id)
    entry.status = EntryStatus.fulfilled
    if moving:  # the earlier slot replaces the later one, which becomes free for somebody else
        freed = booking.cancel(db, old, actor)
        if freed:
            fill(db, *freed, trigger=f"Visit #{old.id} was replaced by an earlier one")
    reminders.notify(db, entry.patient.user_id, "booking", "Your new time is booked",
                     f"{reminders.describe(appointment)}.", appointment.id)
    return appointment


def accept(db: Session, offer: SlotOffer, actor: User) -> Appointment:
    _require_pending(offer)
    if offer.expires_at <= clock.now():
        close(db, offer, OfferStatus.expired)
        db.commit()
        raise HTTPException(409, "This offer has expired")
    offer.status = OfferStatus.accepted
    db.flush()
    return _fulfil(db, offer.entry, offer.practitioner, offer.starts_at, actor)


def _require_pending(offer: SlotOffer) -> None:
    if offer.status != OfferStatus.pending:
        raise HTTPException(409, "This offer is already closed")


def decline(db: Session, offer: SlotOffer, actor: User) -> None:
    _require_pending(offer)
    audit.record(db, actor, "offer.decline", "offer", offer.id)
    close(db, offer, OfferStatus.declined)


def close(db: Session, offer: SlotOffer, status: OfferStatus) -> None:
    """Ends an offer, puts the person back in the queue and moves on to the next one."""
    offer.status = status
    if offer.entry.status == EntryStatus.offered:
        offer.entry.status = EntryStatus.waiting
    db.flush()
    fill(db, offer.practitioner_id, offer.starts_at, trigger=f"Offer #{offer.id} was {status.value}")


def sweep(db: Session) -> int:
    """Run by the background worker: closes unanswered offers and requests that are past their dates."""
    expired = db.scalars(select(SlotOffer).where(
        SlotOffer.status == OfferStatus.pending, SlotOffer.expires_at <= clock.now())
        .with_for_update(of=SlotOffer, skip_locked=True)).all()
    for offer in expired:
        close(db, offer, OfferStatus.expired)
    for entry in db.scalars(select(WaitlistEntry).where(
            WaitlistEntry.status == EntryStatus.waiting, WaitlistEntry.latest < clock.today())):
        entry.status = EntryStatus.withdrawn
    return len(expired)
