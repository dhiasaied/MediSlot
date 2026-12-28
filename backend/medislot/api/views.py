"""What each role gets to see. Fields are added per role, never removed afterwards."""
from .. import clock
from ..models import (
    AgentRun,
    Appointment,
    Intake,
    Notification,
    Patient,
    Practitioner,
    Role,
    SlotOffer,
    Specialty,
    User,
    WaitlistEntry,
)
from ..security import CLINICAL


def iso(value):
    return clock.local(value).isoformat(timespec="seconds") if value else None


def user(u: User) -> dict:
    return {"id": u.id, "email": u.email, "full_name": u.full_name, "role": u.role.value, "is_active": u.is_active,
            "practitioner_id": u.practitioner.id if u.practitioner else None,
            "patient_id": u.patient.id if u.patient else None}


def specialty(s: Specialty) -> dict:
    return {"id": s.id, "name": s.name, "description": s.description, "icon": s.icon}


def practitioner(p: Practitioner, next_free=None) -> dict:
    return {"id": p.id, "full_name": p.full_name, "bio": p.bio, "room": p.room, "slot_minutes": p.slot_minutes,
            "is_active": p.is_active, "specialty": specialty(p.specialty), "next_free": iso(next_free)}


def patient(p: Patient) -> dict:
    return {"id": p.id, "full_name": p.full_name, "birth_date": p.birth_date.isoformat(), "phone": p.phone,
            "distance_km": round(p.distance_km, 1), "reminders_enabled": p.reminders_enabled,
            "has_account": p.user_id is not None}


def intake_state(i: Intake | None, viewer: User) -> dict | None:
    if i is None:
        return None
    base = {"id": i.id, "status": i.status.value}
    if viewer.role == Role.patient:
        return base
    level = i.final_urgency or i.urgency
    return {**base, "urgency": level.value if level else None, "overridden": bool(i.final_urgency and i.final_urgency != i.urgency),
            "needs_human": i.needs_human, "reviewed": i.reviewed_at is not None}


def appointment(a: Appointment, viewer: User) -> dict:
    data = {"id": a.id, "starts_at": iso(a.starts_at), "ends_at": iso(a.ends_at), "status": a.status.value,
            "visit_type": a.visit_type, "practitioner": practitioner(a.practitioner),
            "intake": intake_state(a.intake, viewer), "reschedules": a.reschedules}
    if viewer.role != Role.patient:
        data |= {"patient": patient(a.patient), "is_overbook": a.is_overbook, "source": a.source, "risk": a.risk,
                 "risk_band": a.risk_band, "risk_factors": a.risk_factors or [], "model_version": a.model_version,
                 "booked_at": iso(a.booked_at)}
    return data


def intake(i: Intake, viewer: User, question: dict | None) -> dict:
    data = {**intake_state(i, viewer), "appointment_id": i.appointment_id, "messages": i.messages, "question": question}
    if viewer.role in CLINICAL:
        data |= {"estimate": i.urgency.value if i.urgency else None, "confidence": i.confidence, "reasons": i.reasons or [],
                 "summary": i.summary, "final_urgency": i.final_urgency.value if i.final_urgency else None,
                 "note": (i.review_note or {}).get("text"), "reviewer": i.reviewer.full_name if i.reviewer else None,
                 "reviewed_at": iso(i.reviewed_at), "finished_at": iso(i.finished_at),
                 "appointment": appointment(i.appointment, viewer)}
    return data


def entry(e: WaitlistEntry, viewer: User) -> dict:
    data = {"id": e.id, "specialty": specialty(e.specialty), "status": e.status.value, "day_part": e.day_part,
            "practitioner": practitioner(e.practitioner) if e.practitioner else None, "auto_book": e.auto_book,
            "earliest": e.earliest.isoformat(), "latest": e.latest.isoformat(), "created_at": iso(e.created_at),
            "appointment_id": e.appointment_id}
    if viewer.role != Role.patient:
        data |= {"patient": patient(e.patient), "priority": e.priority}
    return data


def offer(o: SlotOffer, viewer: User) -> dict:
    data = {"id": o.id, "entry_id": o.entry_id, "starts_at": iso(o.starts_at), "ends_at": iso(o.ends_at),
            "status": o.status.value, "expires_at": iso(o.expires_at),
            "seconds_left": max(int((o.expires_at - clock.now()).total_seconds()), 0),
            "practitioner": practitioner(o.practitioner)}
    if viewer.role != Role.patient:
        data |= {"patient": patient(o.entry.patient), "score": o.score, "created_at": iso(o.created_at)}
    return data


def notification(n: Notification) -> dict:
    return {"id": n.id, "kind": n.kind, "title": n.title, "body": n.body, "asks_confirmation": n.asks_confirmation,
            "appointment_id": n.appointment_id, "sent_at": iso(n.sent_at), "read": n.read_at is not None}


def run(r: AgentRun) -> dict:
    return {"id": r.id, "agent": r.agent, "trigger": r.trigger, "outcome": r.outcome, "steps": r.steps,
            "created_at": iso(r.created_at)}
