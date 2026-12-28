"""Every change to an appointment goes through here, whoever asks for it."""
from datetime import datetime

from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from .. import clock
from ..agents import reminders
from ..ml import features
from ..ml.predictor import get_predictor
from ..models import ACTIVE, OPEN, Appointment, Patient, Practitioner, Role, Status, User
from . import audit, scheduling


def _busy(db: Session, patient_id: int, start: datetime, end: datetime, ignore: int | None = None) -> bool:
    query = select(Appointment.id).where(
        Appointment.patient_id == patient_id, Appointment.status.in_(ACTIVE),
        Appointment.starts_at < end, Appointment.ends_at > start)
    if ignore:
        query = query.where(Appointment.id != ignore)
    return db.scalar(query.limit(1)) is not None


def score(db: Session, appointment: Appointment) -> None:
    predictor = get_predictor()
    if predictor is None:
        return
    inputs = features.build(db, appointment.patient, appointment.starts_at, appointment.booked_at or clock.now(),
                            appointment.visit_type, appointment.reschedules)
    result = predictor.predict(inputs)
    appointment.risk, appointment.risk_band = result["risk"], result["band"]
    appointment.risk_factors, appointment.model_version = result["factors"], result["version"]


def _flush(db: Session) -> None:
    try:
        db.flush()
    except IntegrityError as error:
        db.rollback()
        if "uq_active_slot" in str(error.orig):
            raise HTTPException(409, "Someone just took this time. Please choose another one.") from None
        raise


def _claim(db: Session, practitioner: Practitioner, starts_at: datetime, patient_id: int, *,
           for_entry: int | None = None, ignore: int | None = None):
    slot = scheduling.find_slot(db, practitioner, starts_at, for_entry=for_entry)
    if slot is None:
        raise HTTPException(422, "This time is not part of the practitioner's schedule")
    if not slot.bookable:
        raise HTTPException(409, "This time is no longer available. Please choose another one.")
    if _busy(db, patient_id, slot.starts_at, slot.ends_at, ignore):
        raise HTTPException(409, "There is already an appointment at this time")
    return slot


def book(db: Session, *, patient: Patient, practitioner: Practitioner, starts_at: datetime, visit_type: str,
         actor: User | None, source: str, for_entry: int | None = None) -> Appointment:
    if not practitioner.is_active:
        raise HTTPException(422, "This practitioner is not taking appointments")
    slot = _claim(db, practitioner, starts_at, patient.id, for_entry=for_entry)
    appointment = Appointment(patient=patient, practitioner=practitioner, starts_at=slot.starts_at,
                              ends_at=slot.ends_at, visit_type=visit_type, source=source, booked_at=clock.now(),
                              status=Status.booked, is_overbook=slot.state == "extra", reschedules=0)
    db.add(appointment)
    _flush(db)
    score(db, appointment)
    reminders.plan(db, appointment)
    audit.record(db, actor, "appointment.book", "appointment", appointment.id, source=source)
    return appointment


def _require_open(appointment: Appointment) -> None:
    if appointment.status not in OPEN:
        raise HTTPException(409, "This appointment can no longer be changed")
    if appointment.starts_at <= clock.now():
        raise HTTPException(409, "This appointment has already started")


def confirm(db: Session, appointment: Appointment, actor: User | None) -> None:
    _require_open(appointment)
    appointment.status, appointment.confirmed_at = Status.confirmed, clock.now()
    reminders.after_confirmation(db, appointment)
    audit.record(db, actor, "appointment.confirm", "appointment", appointment.id)


def cancel(db: Session, appointment: Appointment, actor: User | None) -> tuple[int, datetime] | None:
    """Returns the freed slot so the caller can hand it to the waiting-list agent."""
    _require_open(appointment)
    appointment.status, appointment.cancelled_at = Status.cancelled, clock.now()
    reminders.cancel(db, appointment)
    audit.record(db, actor, "appointment.cancel", "appointment", appointment.id)
    db.flush()
    return None if appointment.is_overbook else (appointment.practitioner_id, appointment.starts_at)


def reschedule(db: Session, appointment: Appointment, starts_at: datetime, actor: User | None):
    _require_open(appointment)
    freed = None if appointment.is_overbook else (appointment.practitioner_id, appointment.starts_at)
    slot = _claim(db, appointment.practitioner, starts_at, appointment.patient_id, ignore=appointment.id)
    appointment.starts_at, appointment.ends_at = slot.starts_at, slot.ends_at
    appointment.is_overbook = slot.state == "extra"
    appointment.status, appointment.confirmed_at = Status.booked, None
    appointment.reschedules += 1
    _flush(db)
    score(db, appointment)
    reminders.cancel(db, appointment)
    reminders.plan(db, appointment)
    audit.record(db, actor, "appointment.reschedule", "appointment", appointment.id)
    return freed


MOVES = {  # what the front desk and doctors may record on the day
    Status.arrived: OPEN, Status.completed: (Status.arrived,), Status.no_show: OPEN,
}


def set_outcome(db: Session, appointment: Appointment, target: Status, actor: User) -> None:
    if target not in MOVES or appointment.status not in MOVES[target]:
        raise HTTPException(409, f"An appointment that is {appointment.status.value} cannot become {target.value}")
    if target == Status.no_show and appointment.starts_at > clock.now():
        raise HTTPException(409, "A visit cannot be marked as missed before it starts")
    if target == Status.arrived and clock.local(appointment.starts_at).date() != clock.today():
        raise HTTPException(409, "Patients can only be checked in on the day of the visit")
    appointment.status = target
    reminders.cancel(db, appointment)
    audit.record(db, actor, f"appointment.{target.value}", "appointment", appointment.id)


def visible_to(db: Session, user: User, appointment_id: int) -> Appointment:
    """Loads an appointment the user may open. A refusal looks like a missing record on purpose."""
    appointment = db.get(Appointment, appointment_id)
    allowed = appointment is not None and (
        user.role in (Role.reception, Role.nurse, Role.admin)
        or (user.role == Role.patient and appointment.patient.user_id == user.id)
        or (user.role == Role.doctor and appointment.practitioner.user_id == user.id))
    if not allowed:
        raise HTTPException(404, "Appointment not found")
    return appointment
