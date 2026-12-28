"""Practitioners, slots, appointments, waiting list and questionnaires."""
from datetime import date, timedelta
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import AwareDatetime, BaseModel, Field, model_validator
from sqlalchemy import or_, select
from sqlalchemy.orm import Session, joinedload

from .. import clock
from ..agents import intake as intake_agent
from ..agents import reminders, waitlist
from ..db import get_db
from ..models import (
    OPEN,
    Appointment,
    EntryStatus,
    Intake,
    IntakeStatus,
    OfferStatus,
    Patient,
    Practitioner,
    Role,
    SlotOffer,
    Specialty,
    Status,
    Urgency,
    User,
    WaitlistEntry,
)
from ..security import CLINICAL, DESK, STAFF, allow, current_user
from ..services import audit, booking, scheduling
from . import views

router = APIRouter(tags=["care"])
VisitType = Literal["first_visit", "follow_up", "check_up", "procedure"]


# ---------------------------------------------------------------- practitioners

@router.get("/specialties")
def specialties(_: User = Depends(current_user), db: Session = Depends(get_db)):
    return [views.specialty(s) for s in db.scalars(select(Specialty).order_by(Specialty.name))]


@router.get("/practitioners")
def practitioners(specialty_id: int | None = None, q: str = Query("", max_length=80), _: User = Depends(current_user),
                  db: Session = Depends(get_db)):
    query = select(Practitioner).join(Specialty).where(Practitioner.is_active)
    if specialty_id:
        query = query.where(Practitioner.specialty_id == specialty_id)
    if q.strip():
        query = query.where(or_(Practitioner.full_name.icontains(q.strip(), autoescape=True),
                                Specialty.name.icontains(q.strip(), autoescape=True)))
    rows = db.scalars(query.order_by(Practitioner.full_name)).unique().all()
    return [views.practitioner(p, scheduling.next_free(db, p)) for p in rows]


def _practitioner(db: Session, pid: int) -> Practitioner:
    row = db.get(Practitioner, pid)
    if row is None or not row.is_active:
        raise HTTPException(404, "Practitioner not found")
    return row


@router.get("/practitioners/{pid}/slots")
def slots(pid: int, start: date, days: int = Query(7, ge=1, le=31), offer_id: int | None = None,
          _: User = Depends(current_user), db: Session = Depends(get_db)):
    """Free times only: who holds the other ones is nobody's business."""
    p = _practitioner(db, pid)
    result = []
    for offset in range(days):
        day = start + timedelta(days=offset)
        states = scheduling.day_slots(db, p, day)
        result.append({"date": day.isoformat(), "open": bool(states), "slots": [
            {"starts_at": views.iso(s.starts_at), "ends_at": views.iso(s.ends_at), "available": s.bookable} for s in states]})
    return result


# ---------------------------------------------------------------- appointments

class BookIn(BaseModel):
    practitioner_id: int
    starts_at: AwareDatetime
    visit_type: VisitType = "follow_up"
    patient_id: int | None = None  # staff only


class MoveIn(BaseModel):
    starts_at: AwareDatetime


class OutcomeIn(BaseModel):
    status: Literal["arrived", "completed", "no_show"]


@router.get("/appointments")
def appointments(start: date | None = None, end: date | None = None, practitioner_id: int | None = None,
                 patient_id: int | None = None, user: User = Depends(current_user), db: Session = Depends(get_db)):
    query = select(Appointment).options(joinedload(Appointment.intake))
    if user.role == Role.patient:
        query = query.where(Appointment.patient_id == user.patient.id)
    elif user.role == Role.doctor:
        if user.practitioner is None:
            return []
        query = query.where(Appointment.practitioner_id == user.practitioner.id)
    if practitioner_id:
        query = query.where(Appointment.practitioner_id == practitioner_id)
    if patient_id and user.role != Role.patient:
        query = query.where(Appointment.patient_id == patient_id)
    if start:
        query = query.where(Appointment.starts_at >= clock.day_bounds(start)[0])
    if end:
        query = query.where(Appointment.starts_at < clock.day_bounds(end)[1])
    rows = db.scalars(query.order_by(Appointment.starts_at.desc()).limit(500)).unique().all()
    return [views.appointment(a, user) for a in reversed(rows)]


@router.post("/appointments", status_code=201)
def book(data: BookIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    if user.role == Role.patient:
        person = user.patient
    elif user.role in DESK:
        person = db.get(Patient, data.patient_id) if data.patient_id else None
        if person is None:
            raise HTTPException(422, "Choose a patient")
    else:
        raise HTTPException(403, "Your role cannot do this")
    row = booking.book(db, patient=person, practitioner=_practitioner(db, data.practitioner_id), starts_at=data.starts_at,
                       visit_type=data.visit_type, actor=user, source="patient" if user.role == Role.patient else "staff")
    db.commit()
    return views.appointment(row, user)


@router.get("/appointments/{aid}")
def appointment(aid: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    return views.appointment(booking.visible_to(db, user, aid), user)


def _editable(db: Session, user: User, aid: int) -> Appointment:
    if user.role not in (Role.patient, *DESK):
        raise HTTPException(403, "Your role cannot do this")
    return booking.visible_to(db, user, aid)


@router.post("/appointments/{aid}/confirm")
def confirm(aid: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    row = _editable(db, user, aid)
    booking.confirm(db, row, user)
    db.commit()
    return views.appointment(row, user)


@router.post("/appointments/{aid}/reschedule")
def reschedule(aid: int, data: MoveIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    row = _editable(db, user, aid)
    freed = booking.reschedule(db, row, data.starts_at, user)
    db.commit()
    waitlist.fill_after(db, freed, f"Visit #{aid} was rescheduled")
    return views.appointment(row, user)


@router.post("/appointments/{aid}/cancel")
def cancel(aid: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    row = _editable(db, user, aid)
    freed = booking.cancel(db, row, user)
    db.commit()
    waitlist.fill_after(db, freed, f"Visit #{aid} was cancelled")
    return views.appointment(row, user)


@router.post("/appointments/{aid}/outcome")
def outcome(aid: int, data: OutcomeIn, user: User = Depends(allow(*STAFF)), db: Session = Depends(get_db)):
    row = booking.visible_to(db, user, aid)
    booking.set_outcome(db, row, Status(data.status), user)
    db.commit()
    return views.appointment(row, user)


# ---------------------------------------------------------------- waiting list

class EntryIn(BaseModel):
    specialty_id: int
    practitioner_id: int | None = None
    appointment_id: int | None = None
    earliest: date
    latest: date
    day_part: Literal["any", "morning", "afternoon"] = "any"
    auto_book: bool = False
    patient_id: int | None = None

    @model_validator(mode="after")
    def dates(self):
        if self.latest < self.earliest or self.latest < clock.today():
            raise ValueError("The last date must come after the first one")
        return self


class PriorityIn(BaseModel):
    priority: int = Field(ge=0, le=2)


@router.get("/waitlist")
def entries(user: User = Depends(current_user), db: Session = Depends(get_db)):
    query = select(WaitlistEntry).where(WaitlistEntry.status.in_((EntryStatus.waiting, EntryStatus.offered)))
    if user.role == Role.patient:
        query = query.where(WaitlistEntry.patient_id == user.patient.id)
    elif user.role not in DESK:
        raise HTTPException(403, "Your role cannot do this")
    return [views.entry(e, user) for e in db.scalars(query.order_by(WaitlistEntry.priority.desc(), WaitlistEntry.created_at)).unique()]


@router.post("/waitlist", status_code=201)
def join(data: EntryIn, user: User = Depends(allow(Role.patient, *DESK)), db: Session = Depends(get_db)):
    person = user.patient if user.role == Role.patient else (db.get(Patient, data.patient_id) if data.patient_id else None)
    if person is None:
        raise HTTPException(422, "Choose a patient")
    if db.get(Specialty, data.specialty_id) is None:
        raise HTTPException(422, "Choose a specialty")
    if data.practitioner_id and _practitioner(db, data.practitioner_id).specialty_id != data.specialty_id:
        raise HTTPException(422, "This practitioner has another specialty")
    if data.appointment_id:
        linked = db.get(Appointment, data.appointment_id)
        if linked is None or linked.patient_id != person.id or linked.status not in OPEN:
            raise HTTPException(422, "This appointment cannot be moved earlier")
    twice = db.scalar(select(WaitlistEntry.id).where(
        WaitlistEntry.patient_id == person.id, WaitlistEntry.specialty_id == data.specialty_id,
        WaitlistEntry.status.in_((EntryStatus.waiting, EntryStatus.offered))).limit(1))
    if twice:
        raise HTTPException(409, "There is already a request for this specialty")
    row = WaitlistEntry(patient=person, **data.model_dump(exclude={"patient_id"}), created_at=clock.now(), priority=0,
                        status=EntryStatus.waiting)
    db.add(row)
    db.flush()
    audit.record(db, user, "waitlist.join", "waitlist", row.id)
    db.commit()
    return views.entry(row, user)


def _entry(db: Session, user: User, eid: int) -> WaitlistEntry:
    row = db.get(WaitlistEntry, eid)
    if row is None or (user.role == Role.patient and row.patient_id != user.patient.id):
        raise HTTPException(404, "Request not found")
    return row


@router.delete("/waitlist/{eid}", status_code=204)
def leave(eid: int, user: User = Depends(allow(Role.patient, *DESK)), db: Session = Depends(get_db)):
    row = _entry(db, user, eid)
    pending = db.scalars(select(SlotOffer).where(SlotOffer.entry_id == eid, SlotOffer.status == OfferStatus.pending)).all()
    row.status = EntryStatus.withdrawn
    for offer in pending:
        waitlist.close(db, offer, OfferStatus.declined)
    audit.record(db, user, "waitlist.leave", "waitlist", eid)
    db.commit()


@router.post("/waitlist/{eid}/priority")
def prioritise(eid: int, data: PriorityIn, user: User = Depends(allow(Role.nurse, Role.admin)), db: Session = Depends(get_db)):
    row = _entry(db, user, eid)
    row.priority = data.priority
    audit.record(db, user, "waitlist.priority", "waitlist", eid, priority=data.priority)
    db.commit()
    return views.entry(row, user)


@router.get("/offers")
def offers(user: User = Depends(allow(Role.patient, *DESK)), db: Session = Depends(get_db)):
    query = select(SlotOffer).join(WaitlistEntry).order_by(SlotOffer.id.desc()).limit(40)
    if user.role == Role.patient:
        query = query.where(WaitlistEntry.patient_id == user.patient.id, SlotOffer.status == OfferStatus.pending,
                            SlotOffer.expires_at > clock.now())
    return [views.offer(o, user) for o in db.scalars(query).unique()]


def _offer(db: Session, user: User, oid: int) -> SlotOffer:
    row = db.scalar(select(SlotOffer).where(SlotOffer.id == oid).with_for_update(of=SlotOffer))
    if row is None or (user.role == Role.patient and row.entry.patient_id != user.patient.id):
        raise HTTPException(404, "Offer not found")
    return row


@router.post("/offers/{oid}/accept")
def accept(oid: int, user: User = Depends(allow(Role.patient, *DESK)), db: Session = Depends(get_db)):
    row = waitlist.accept(db, _offer(db, user, oid), user)
    db.commit()
    return views.appointment(row, user)


@router.post("/offers/{oid}/decline", status_code=204)
def decline(oid: int, user: User = Depends(allow(Role.patient, *DESK)), db: Session = Depends(get_db)):
    waitlist.decline(db, _offer(db, user, oid), user)
    db.commit()


# ---------------------------------------------------------------- questionnaire and triage

class AnswerIn(BaseModel):
    key: str = Field(max_length=40)
    value: str | int | list[str]


class ReviewIn(BaseModel):
    urgency: Urgency
    note: str = Field(default="", max_length=1000)


def _intake_view(row: Intake, user: User) -> dict:
    question = intake_agent.next_question(row.answers) if row.status == IntakeStatus.in_progress else None
    return views.intake(row, user, question)


@router.post("/appointments/{aid}/intake")
def open_intake(aid: int, user: User = Depends(allow(Role.patient)), db: Session = Depends(get_db)):
    row = booking.visible_to(db, user, aid)
    if row.intake is None and row.status not in OPEN:
        raise HTTPException(409, "This appointment is closed")
    state = intake_agent.start(db, row)
    db.commit()
    return _intake_view(state, user)


@router.post("/appointments/{aid}/intake/answer")
def answer(aid: int, data: AnswerIn, user: User = Depends(allow(Role.patient)), db: Session = Depends(get_db)):
    row = booking.visible_to(db, user, aid)
    if row.intake is None:
        raise HTTPException(404, "Start the questionnaire first")
    state = intake_agent.answer(db, row.intake, data.key, data.value)
    db.commit()
    return _intake_view(state, user)


@router.get("/appointments/{aid}/intake")
def read_intake(aid: int, user: User = Depends(allow(*CLINICAL)), db: Session = Depends(get_db)):
    row = booking.visible_to(db, user, aid)
    if row.intake is None:
        raise HTTPException(404, "This patient has not answered yet")
    audit.record(db, user, "intake.read", "appointment", aid)
    db.commit()
    return _intake_view(row.intake, user)


@router.get("/triage")
def triage_queue(user: User = Depends(allow(*CLINICAL)), db: Session = Depends(get_db)):
    query = select(Intake).join(Appointment).where(Intake.urgency.is_not(None), Appointment.status.in_(OPEN + (Status.arrived,)))
    if user.role == Role.doctor:
        if user.practitioner is None:
            return []
        query = query.where(Appointment.practitioner_id == user.practitioner.id)
    rows = db.scalars(query).unique().all()
    rows.sort(key=lambda i: (i.reviewed_at is not None, not i.needs_human, -(i.final_urgency or i.urgency).rank,
                             i.appointment.starts_at))
    return [{**views.appointment(i.appointment, user), "reason": i.answers.get("reason"), "confidence": i.confidence,
             "finished_at": views.iso(i.finished_at)} for i in rows]


@router.post("/appointments/{aid}/intake/review")
def review(aid: int, data: ReviewIn, user: User = Depends(allow(*CLINICAL)), db: Session = Depends(get_db)):
    row = booking.visible_to(db, user, aid)
    state = row.intake
    if state is None or state.urgency is None:
        raise HTTPException(409, "There is nothing to review yet")
    if data.urgency.rank < state.urgency.rank and not data.note.strip():
        raise HTTPException(422, "Add a short note when you lower an estimate")
    state.final_urgency, state.review_note = data.urgency, {"text": data.note.strip()} if data.note.strip() else None
    state.reviewed_by, state.reviewed_at, state.reviewer = user.id, clock.now(), user
    state.needs_human, state.status = False, IntakeStatus.reviewed
    audit.record(db, user, "triage.review", "appointment", aid, estimate=state.urgency.value, final=data.urgency.value)
    db.commit()
    return _intake_view(state, user)


@router.get("/reminders/call-list")
def call_list(user: User = Depends(allow(*DESK)), db: Session = Depends(get_db)):
    return [views.appointment(a, user) for a in reminders.call_list(db)]
