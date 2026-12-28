"""Reminder agent: the higher the no-show estimate, the earlier and the more often it reaches out."""
from datetime import datetime, timedelta

from sqlalchemy import select
from sqlalchemy.orm import Session

from .. import clock
from ..models import OPEN, AgentRun, Appointment, NoticeStatus, Notification, Status
from ..services import push

# (hours before the visit, asks for a confirmation)
PLANS = {
    "low": [(24, False)],
    "medium": [(72, True), (24, True)],
    "high": [(168, True), (72, True), (24, True), (3, False)],
}
QUIET_START, QUIET_END = 21, 8  # no message during the night, clinic time


def outside_quiet_hours(when: datetime) -> datetime:
    """Moves a night-time message back to the evening before, so it is never late."""
    moment = clock.local(when)
    if moment.hour >= QUIET_START:
        return moment.replace(hour=QUIET_START - 1, minute=30)
    if moment.hour < QUIET_END:
        return (moment - timedelta(days=1)).replace(hour=QUIET_START - 1, minute=30)
    return moment


def describe(appointment: Appointment) -> str:
    start = clock.local(appointment.starts_at)
    return f"{appointment.practitioner.full_name}, {start:%A} {start.day} {start:%B} at {start:%H:%M}"


def plan(db: Session, appointment: Appointment) -> list[Notification]:
    patient = appointment.patient
    if patient.user_id is None or not patient.reminders_enabled:
        return []
    band = appointment.risk_band or "medium"  # without a model, everybody gets the middle plan
    now, made = clock.now(), []
    for hours, asks in PLANS[band]:
        when = outside_quiet_hours(appointment.starts_at - timedelta(hours=hours))
        if when <= now + timedelta(minutes=5) or any(abs(when - n.scheduled_for) < timedelta(hours=2) for n in made):
            continue
        text = describe(appointment)
        notice = Notification(
            user_id=patient.user_id, appointment_id=appointment.id, kind="reminder", asks_confirmation=asks,
            title="Can you make it?" if asks else "Your visit is coming up",
            body=f"{text}. Confirm, move or cancel in one tap." if asks else f"{text}. See you soon.",
            status=NoticeStatus.scheduled, scheduled_for=when)
        db.add(notice)
        made.append(notice)
    db.add(AgentRun(
        agent="reminders", trigger=f"Visit #{appointment.id} was scheduled", outcome=f"{len(made)} reminders planned",
        steps=[{"step": "observe", "text": f"No-show estimate is {band}"},
               {"step": "decide", "text": f"Use the {band} plan: " + ", ".join(f"{h} h before" for h, _ in PLANS[band])},
               {"step": "act", "text": f"Planned {len(made)} messages, skipping past times and night hours"}]))
    return made


def _scheduled(db: Session, appointment: Appointment) -> list[Notification]:
    return list(db.scalars(select(Notification).where(
        Notification.appointment_id == appointment.id, Notification.kind == "reminder",
        Notification.status == NoticeStatus.scheduled)))


def cancel(db: Session, appointment: Appointment) -> None:
    db.flush()
    for notice in _scheduled(db, appointment):
        notice.status = NoticeStatus.cancelled


def after_confirmation(db: Session, appointment: Appointment) -> None:
    """A confirmed patient has answered: stop asking and keep one last note."""
    db.flush()
    waiting = sorted(_scheduled(db, appointment), key=lambda n: n.scheduled_for)
    for notice in waiting[:-1]:
        notice.status = NoticeStatus.cancelled
    if waiting:
        waiting[-1].asks_confirmation = False
        waiting[-1].title = "Your visit is coming up"
        waiting[-1].body = f"{describe(appointment)}. See you soon."


def notify(db: Session, user_id: int | None, kind: str, title: str, body: str, appointment_id: int | None = None):
    """Sends a message now."""
    if user_id is None:
        return None
    notice = Notification(user_id=user_id, appointment_id=appointment_id, kind=kind, title=title, body=body,
                          status=NoticeStatus.scheduled, scheduled_for=clock.now())
    db.add(notice)
    db.flush()
    _send(db, notice)
    return notice


def _send(db: Session, notice: Notification) -> None:
    notice.push_result = push.deliver(db, notice)
    notice.status, notice.sent_at = NoticeStatus.sent, clock.now()


def dispatch_due(db: Session) -> int:
    due = db.scalars(select(Notification).where(
        Notification.status == NoticeStatus.scheduled, Notification.scheduled_for <= clock.now())
        .order_by(Notification.scheduled_for).limit(200).with_for_update(skip_locked=True)).all()
    sent = 0
    for notice in due:
        appointment = db.get(Appointment, notice.appointment_id) if notice.appointment_id else None
        if notice.kind == "reminder" and (appointment is None or appointment.status not in OPEN
                                          or appointment.starts_at <= clock.now()):
            notice.status = NoticeStatus.cancelled
            continue
        _send(db, notice)
        sent += 1
    return sent


def call_list(db: Session, hours: int = 72) -> list[Appointment]:
    """High-risk visits nobody has confirmed: a phone call from a person works better than a fifth message."""
    now = clock.now()
    return list(db.scalars(select(Appointment).where(
        Appointment.status == Status.booked, Appointment.risk_band == "high", Appointment.starts_at > now,
        Appointment.starts_at < now + timedelta(hours=hours)).order_by(Appointment.starts_at)))
