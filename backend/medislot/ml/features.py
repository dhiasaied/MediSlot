"""One definition of the model inputs, shared by training and by the live API."""
from datetime import datetime

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from .. import clock
from ..models import Appointment, Patient, Status
from .synthetic import smoothed_rate

NUMERIC = ["lead_days", "hour", "weekday", "age", "distance_km", "prior_visits", "prior_no_show_rate",
           "days_since_last", "is_new", "reschedules", "reminders_enabled"]
CATEGORICAL = ["visit_type"]
FEATURES = NUMERIC + CATEGORICAL

LABELS = {
    "lead_days": "Time between booking and visit",
    "hour": "Time of day",
    "weekday": "Day of the week",
    "age": "Age group",
    "distance_km": "Distance to the clinic",
    "prior_visits": "Number of past visits",
    "prior_no_show_rate": "Attendance history",
    "days_since_last": "Time since the last visit",
    "is_new": "New patient",
    "reschedules": "Times rescheduled",
    "reminders_enabled": "Reminder setting",
    "visit_type": "Type of visit",
}


def build(db: Session, patient: Patient, starts_at: datetime, booked_at: datetime, visit_type: str,
          reschedules: int) -> dict:
    """Only uses what was already known when the visit was booked."""
    done = (Status.completed, Status.no_show)
    visits, missed, last = db.execute(
        select(func.count(), func.count().filter(Appointment.status == Status.no_show), func.max(Appointment.starts_at))
        .select_from(Appointment)
        .where(Appointment.patient_id == patient.id, Appointment.status.in_(done), Appointment.starts_at < booked_at)
    ).one()
    start = clock.local(starts_at)
    return dict(
        lead_days=max((starts_at - booked_at).total_seconds() / 86400, 0),
        hour=start.hour, weekday=start.weekday(),
        age=(start.date() - patient.birth_date).days / 365.25,
        distance_km=patient.distance_km, prior_visits=visits,
        prior_no_show_rate=smoothed_rate(missed, visits),
        days_since_last=min((starts_at - last).days, 730) if last else 730,
        is_new=int(visits == 0), reschedules=reschedules,
        reminders_enabled=int(patient.reminders_enabled), visit_type=visit_type,
    )
