"""Back-office: patients, team, schedules, insights, overbooking, model and audit."""
from collections import Counter
from datetime import date, time, timedelta

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import AwareDatetime, BaseModel, EmailStr, Field, field_validator
from sqlalchemy import func, select
from sqlalchemy.orm import Session, joinedload

from .. import clock, security
from ..agents import reminders, waitlist
from ..db import get_db
from ..ml.predictor import get_predictor
from ..ml.simulation import Costs, Slot, compare
from ..models import (
    OPEN,
    AgentRun,
    Appointment,
    AuditLog,
    ClinicSettings,
    EntryStatus,
    Intake,
    NoticeStatus,
    Notification,
    OverbookOpening,
    Patient,
    Practitioner,
    Role,
    ScheduleRule,
    SimulationRun,
    Specialty,
    Status,
    TimeOff,
    Urgency,
    User,
    WaitlistEntry,
)
from ..security import DESK, STAFF, allow
from ..services import audit, scheduling
from . import views

router = APIRouter(tags=["practice"])
admin_only = allow(Role.admin)


# ---------------------------------------------------------------- day overview

@router.get("/board")
def board(day: date | None = None, user: User = Depends(allow(*STAFF)), db: Session = Depends(get_db)):
    """One day, one row per practitioner, every slot with its state."""
    day = day or clock.today()
    query = select(Practitioner).where(Practitioner.is_active).order_by(Practitioner.full_name)
    if user.role == Role.doctor:
        query = query.where(Practitioner.user_id == user.id)
    lanes = []
    for p in db.scalars(query).unique().all():
        lanes.append({"practitioner": views.practitioner(p), "slots": [
            {"starts_at": views.iso(s.starts_at), "ends_at": views.iso(s.ends_at), "state": s.state,
             "appointments": [views.appointment(a, user) for a in s.appointments]} for s in scheduling.day_slots(db, p, day)]})
    return {"date": day.isoformat(), "lanes": lanes}


@router.get("/overview")
def overview(user: User = Depends(allow(*STAFF)), db: Session = Depends(get_db)):
    low, high = clock.day_bounds(clock.today())
    scope = [Appointment.practitioner_id == (user.practitioner.id if user.practitioner else 0)] if user.role == Role.doctor else []
    today = db.scalars(select(Appointment).where(Appointment.starts_at >= low, Appointment.starts_at < high,
                                                 Appointment.status != Status.cancelled, *scope)).unique().all()
    month_ago = clock.now() - timedelta(days=28)
    past = Counter(dict(db.execute(select(Appointment.status, func.count()).where(
        Appointment.starts_at >= month_ago, Appointment.starts_at < clock.now(),
        Appointment.status.in_((Status.completed, Status.no_show)), *scope).group_by(Appointment.status)).all()))
    seen = sum(past.values())
    # Eight weeks of attendance, oldest first.
    first = clock.today() - timedelta(days=clock.today().weekday() + 49)
    rows = db.execute(select(Appointment.starts_at, Appointment.status).where(
        Appointment.starts_at >= clock.day_bounds(first)[0], Appointment.starts_at < clock.now(),
        Appointment.status.in_((Status.completed, Status.no_show)), *scope)).all()
    weeks = [{"week": (first + timedelta(weeks=i)).isoformat(), "completed": 0, "no_show": 0} for i in range(8)]
    for start, status in rows:
        weeks[(clock.local(start).date() - first).days // 7][status.value] += 1
    to_review = db.scalar(select(func.count()).select_from(Intake).join(Appointment).where(
        Intake.needs_human, Appointment.status.in_(OPEN), *scope))
    filled = db.scalar(select(func.count()).select_from(Appointment).where(
        Appointment.source == "waitlist", Appointment.booked_at >= month_ago, *scope))
    return {
        "today": {"visits": len(today), "arrived": sum(a.status in (Status.arrived, Status.completed) for a in today),
                  "expected_misses": round(sum(a.risk or 0 for a in today if a.status in OPEN), 1),
                  "high_risk": sum(a.risk_band == "high" and a.status in OPEN for a in today)},
        "no_show_rate": past[Status.no_show] / seen if seen else None, "visits_28_days": seen,
        "to_review": to_review, "refilled": filled,
        "waiting": db.scalar(select(func.count()).select_from(WaitlistEntry).where(
            WaitlistEntry.status.in_((EntryStatus.waiting, EntryStatus.offered)))),
        "to_call": len(reminders.call_list(db)) if user.role in DESK else 0, "weeks": weeks}


# ---------------------------------------------------------------- patients

class PatientIn(BaseModel):
    full_name: str = Field(min_length=2, max_length=120)
    birth_date: date
    phone: str = Field(default="", max_length=40)
    distance_km: float = Field(default=5, ge=0, le=500)
    reminders_enabled: bool = True


@router.get("/patients")
def patients(q: str = Query("", max_length=80), limit: int = Query(40, ge=1, le=100), offset: int = Query(0, ge=0),
             user: User = Depends(allow(*DESK, Role.doctor)), db: Session = Depends(get_db)):
    query = select(Patient)
    if user.role == Role.doctor:  # doctors look up the people they see, not the whole clinic
        query = query.where(Patient.id.in_(select(Appointment.patient_id).where(
            Appointment.practitioner_id == (user.practitioner.id if user.practitioner else 0))))
    if q.strip():
        query = query.where(Patient.full_name.icontains(q.strip(), autoescape=True) | Patient.phone.contains(q.strip(), autoescape=True))
    total = db.scalar(select(func.count()).select_from(query.subquery()))
    rows = db.scalars(query.order_by(Patient.full_name).limit(limit).offset(offset)).all()
    done = (Status.completed, Status.no_show)
    stats = {pid: (n, m) for pid, n, m in db.execute(
        select(Appointment.patient_id, func.count(), func.count().filter(Appointment.status == Status.no_show))
        .where(Appointment.patient_id.in_([p.id for p in rows]), Appointment.status.in_(done)).group_by(Appointment.patient_id))}
    return {"total": total, "items": [{**views.patient(p), "visits": stats.get(p.id, (0, 0))[0],
                                       "missed": stats.get(p.id, (0, 0))[1]} for p in rows]}


@router.post("/patients", status_code=201)
def add_patient(data: PatientIn, user: User = Depends(allow(*DESK)), db: Session = Depends(get_db)):
    if data.birth_date > clock.today():
        raise HTTPException(422, "The date of birth is in the future")
    row = Patient(**data.model_dump())
    db.add(row)
    db.flush()
    audit.record(db, user, "patient.create", "patient", row.id)
    db.commit()
    return views.patient(row)


@router.patch("/patients/{pid}")
def edit_patient(pid: int, data: PatientIn, user: User = Depends(allow(*DESK)), db: Session = Depends(get_db)):
    row = db.get(Patient, pid)
    if row is None:
        raise HTTPException(404, "Patient not found")
    for key, value in data.model_dump().items():
        setattr(row, key, value)
    audit.record(db, user, "patient.update", "patient", pid)
    db.commit()
    return views.patient(row)


# ---------------------------------------------------------------- team and schedules (administrators)

class StaffIn(BaseModel):
    email: EmailStr
    password: str = Field(min_length=10, max_length=200)
    full_name: str = Field(min_length=2, max_length=120)
    role: Role

    @field_validator("role")
    @classmethod
    def staff_role(cls, value: Role):
        if value == Role.patient:
            raise ValueError("Patients create their own account")
        return value


class StaffPatch(BaseModel):
    is_active: bool | None = None
    role: Role | None = None


class RuleIn(BaseModel):
    weekday: int = Field(ge=0, le=6)
    start_time: time
    end_time: time


class PractitionerIn(BaseModel):
    full_name: str = Field(min_length=2, max_length=120)
    specialty_id: int
    bio: str = Field(default="", max_length=500)
    room: str = Field(default="", max_length=30)
    slot_minutes: int = Field(default=30, ge=10, le=120)
    is_active: bool = True
    user_id: int | None = None
    rules: list[RuleIn] = []

    @field_validator("rules")
    @classmethod
    def no_overlap(cls, rules: list[RuleIn]):
        ordered = sorted(rules, key=lambda r: (r.weekday, r.start_time))
        for rule in ordered:
            if rule.start_time >= rule.end_time:
                raise ValueError("Each period must end after it starts")
        for a, b in zip(ordered, ordered[1:]):
            if a.weekday == b.weekday and b.start_time < a.end_time:
                raise ValueError("Two periods overlap on the same day")
        return ordered


class TimeOffIn(BaseModel):
    starts_at: AwareDatetime
    ends_at: AwareDatetime
    reason: str = Field(default="", max_length=120)


class SpecialtyIn(BaseModel):
    name: str = Field(min_length=2, max_length=80)
    description: str = Field(default="", max_length=240)
    icon: str = Field(default="general", max_length=30)


class ClinicIn(BaseModel):
    name: str = Field(min_length=2, max_length=120)
    address: str = Field(default="", max_length=200)
    phone: str = Field(default="", max_length=40)
    offer_minutes: int = Field(ge=10, le=720)
    max_overbook_per_day: int = Field(ge=0, le=8)


@router.get("/staff")
def staff(_: User = Depends(admin_only), db: Session = Depends(get_db)):
    return [views.user(u) for u in db.scalars(select(User).where(User.role != Role.patient).order_by(User.full_name)).unique()]


@router.post("/staff", status_code=201)
def add_staff(data: StaffIn, user: User = Depends(admin_only), db: Session = Depends(get_db)):
    if db.scalar(select(User.id).where(User.email == data.email.lower())):
        raise HTTPException(409, "An account already uses this email")
    row = User(email=data.email.lower(), password_hash=security.hash_password(data.password), full_name=data.full_name,
               role=data.role, is_active=True)
    db.add(row)
    db.flush()
    audit.record(db, user, "staff.create", "user", row.id, role=data.role.value)
    db.commit()
    return views.user(row)


@router.patch("/staff/{uid}")
def edit_staff(uid: int, data: StaffPatch, user: User = Depends(admin_only), db: Session = Depends(get_db)):
    row = db.get(User, uid)
    if row is None or row.role == Role.patient:
        raise HTTPException(404, "Account not found")
    if row.id == user.id:
        raise HTTPException(409, "You cannot change your own access")
    if data.role == Role.patient:
        raise HTTPException(422, "A staff account cannot become a patient account")
    if data.role:
        row.role = data.role
    if data.is_active is not None:
        row.is_active = data.is_active
    security.revoke_all(db, row.id)
    audit.record(db, user, "staff.update", "user", uid, role=row.role.value, active=row.is_active)
    db.commit()
    return views.user(row)


def _schedule(p: Practitioner) -> dict:
    return {**views.practitioner(p), "user_id": p.user_id,
            "rules": [{"weekday": r.weekday, "start_time": f"{r.start_time:%H:%M}", "end_time": f"{r.end_time:%H:%M}"} for r in p.rules],
            "time_off": [{"id": t.id, "starts_at": views.iso(t.starts_at), "ends_at": views.iso(t.ends_at), "reason": t.reason}
                         for t in p.time_off if t.ends_at > clock.now()]}


@router.get("/schedules")
def schedules(_: User = Depends(allow(*DESK)), db: Session = Depends(get_db)):
    return [_schedule(p) for p in db.scalars(select(Practitioner).order_by(Practitioner.full_name)).unique()]


def _save_practitioner(db: Session, row: Practitioner, data: PractitionerIn) -> None:
    if db.get(Specialty, data.specialty_id) is None:
        raise HTTPException(422, "Choose a specialty")
    if data.user_id:
        account = db.get(User, data.user_id)
        if account is None or account.role != Role.doctor:
            raise HTTPException(422, "Link a doctor account")
        if account.practitioner and account.practitioner.id != row.id:
            raise HTTPException(409, "This account is linked to another practitioner")
    for key, value in data.model_dump(exclude={"rules"}).items():
        setattr(row, key, value)
    row.rules = [ScheduleRule(**r.model_dump()) for r in data.rules]


@router.post("/schedules", status_code=201)
def add_practitioner(data: PractitionerIn, user: User = Depends(admin_only), db: Session = Depends(get_db)):
    row = Practitioner()
    _save_practitioner(db, row, data)
    db.add(row)
    db.flush()
    audit.record(db, user, "practitioner.create", "practitioner", row.id)
    db.commit()
    db.refresh(row)
    return _schedule(row)


@router.put("/schedules/{pid}")
def edit_practitioner(pid: int, data: PractitionerIn, user: User = Depends(admin_only), db: Session = Depends(get_db)):
    row = db.get(Practitioner, pid)
    if row is None:
        raise HTTPException(404, "Practitioner not found")
    _save_practitioner(db, row, data)
    audit.record(db, user, "practitioner.update", "practitioner", pid)
    db.commit()
    db.refresh(row)
    return _schedule(row)


@router.post("/schedules/{pid}/time-off", status_code=201)
def add_time_off(pid: int, data: TimeOffIn, user: User = Depends(admin_only), db: Session = Depends(get_db)):
    row = db.get(Practitioner, pid)
    if row is None:
        raise HTTPException(404, "Practitioner not found")
    if data.ends_at <= data.starts_at:
        raise HTTPException(422, "The absence must end after it starts")
    affected = db.scalar(select(func.count()).select_from(Appointment).where(
        Appointment.practitioner_id == pid, Appointment.status.in_(OPEN), Appointment.starts_at < data.ends_at,
        Appointment.ends_at > data.starts_at))
    if affected:
        raise HTTPException(409, f"{affected} booked visits fall in this period. Move them first.")
    row.time_off.append(TimeOff(**data.model_dump()))
    audit.record(db, user, "practitioner.time_off", "practitioner", pid)
    db.commit()
    return _schedule(row)


@router.delete("/schedules/{pid}/time-off/{tid}", status_code=204)
def remove_time_off(pid: int, tid: int, user: User = Depends(admin_only), db: Session = Depends(get_db)):
    row = db.get(TimeOff, tid)
    if row is None or row.practitioner_id != pid:
        raise HTTPException(404, "Absence not found")
    db.delete(row)
    audit.record(db, user, "practitioner.time_off_removed", "practitioner", pid)
    db.commit()


@router.post("/specialties", status_code=201)
def add_specialty(data: SpecialtyIn, user: User = Depends(admin_only), db: Session = Depends(get_db)):
    if db.scalar(select(Specialty.id).where(func.lower(Specialty.name) == data.name.lower())):
        raise HTTPException(409, "This specialty already exists")
    row = Specialty(**data.model_dump())
    db.add(row)
    db.flush()
    audit.record(db, user, "specialty.create", "specialty", row.id)
    db.commit()
    return views.specialty(row)


@router.get("/settings")
def read_settings(_: User = Depends(admin_only), db: Session = Depends(get_db)):
    row = db.scalar(select(ClinicSettings))
    return {k: getattr(row, k) for k in ClinicIn.model_fields}


@router.put("/settings")
def save_settings(data: ClinicIn, user: User = Depends(admin_only), db: Session = Depends(get_db)):
    row = db.scalar(select(ClinicSettings))
    for key, value in data.model_dump().items():
        setattr(row, key, value)
    audit.record(db, user, "clinic.update", "clinic", row.id)
    db.commit()
    return data


# ---------------------------------------------------------------- agents

@router.get("/agents/runs")
def runs(agent: str | None = None, _: User = Depends(allow(*DESK)), db: Session = Depends(get_db)):
    query = select(AgentRun).order_by(AgentRun.id.desc()).limit(50)
    if agent:
        query = query.where(AgentRun.agent == agent)
    return [views.run(r) for r in db.scalars(query)]


class FillIn(BaseModel):
    practitioner_id: int
    starts_at: AwareDatetime


@router.post("/agents/waitlist/fill")
def fill(data: FillIn, user: User = Depends(allow(*DESK)), db: Session = Depends(get_db)):
    """Staff can point the agent at any free slot."""
    waitlist.fill(db, data.practitioner_id, data.starts_at, trigger=f"Asked by {user.full_name}")
    run = db.scalar(select(AgentRun).where(AgentRun.agent == "waitlist").order_by(AgentRun.id.desc()).limit(1))
    audit.record(db, user, "agent.fill", "practitioner", data.practitioner_id)
    db.commit()
    return views.run(run)


@router.get("/reminders")
def reminder_queue(_: User = Depends(allow(*DESK)), db: Session = Depends(get_db)):
    rows = db.execute(select(Notification, Appointment).join(Appointment, Notification.appointment_id == Appointment.id)
                      .where(Notification.kind == "reminder", Notification.status != NoticeStatus.cancelled,
                             Notification.scheduled_for > clock.now() - timedelta(days=3))
                      .order_by(Notification.scheduled_for).limit(120)).unique().all()
    return [{"id": n.id, "title": n.title, "status": n.status.value, "scheduled_for": views.iso(n.scheduled_for),
             "asks_confirmation": n.asks_confirmation, "push_result": n.push_result, "patient": a.patient.full_name,
             "practitioner": a.practitioner.full_name, "starts_at": views.iso(a.starts_at), "risk_band": a.risk_band}
            for n, a in rows]


# ---------------------------------------------------------------- overbooking

class SimulateIn(BaseModel):
    practitioner_id: int
    day: date
    idle_cost: float = Field(default=1.0, ge=0, le=5)
    wait_cost: float = Field(default=0.35, ge=0, le=5)
    overtime_cost: float = Field(default=1.8, ge=0, le=5)


class OpenIn(BaseModel):
    simulation_id: int
    slots: list[AwareDatetime] = Field(min_length=1, max_length=8)


overbook_roles = allow(Role.reception, Role.admin)


@router.post("/overbooking/simulate")
def simulate(data: SimulateIn, user: User = Depends(overbook_roles), db: Session = Depends(get_db)):
    practitioner = db.get(Practitioner, data.practitioner_id)
    if practitioner is None:
        raise HTTPException(404, "Practitioner not found")
    if data.day < clock.today():
        raise HTTPException(422, "Choose today or a later day")
    states = scheduling.day_slots(db, practitioner, data.day)
    if not states:
        raise HTTPException(422, "The practitioner does not work on this day")
    opened = set(db.scalars(select(OverbookOpening.starts_at).where(
        OverbookOpening.practitioner_id == practitioner.id, OverbookOpening.starts_at >= states[0].starts_at,
        OverbookOpening.starts_at <= states[-1].starts_at)))
    base, slots, info = states[0].starts_at, [], []
    for s in states:
        regular = next((a for a in s.appointments if not a.is_overbook), None)
        level = (regular.intake.final_urgency or regular.intake.urgency) if regular and regular.intake else None
        why = None
        if regular is None:
            why = "empty"
        elif s.state == "past" or regular.status == Status.arrived:
            why = "started"
        elif level and level.rank >= Urgency.urgent.rank:
            why = "urgent visit"
        elif s.starts_at in opened:
            why = "already open"
        risk = None if regular is None else 0.0 if regular.status == Status.arrived else (regular.risk if regular.risk is not None else 0.18)
        slots.append(Slot((s.starts_at - base).total_seconds() / 60, risk, protected=why is not None))
        info.append({"starts_at": views.iso(s.starts_at), "risk": risk, "blocked": why,
                     "patient": regular.patient.full_name if regular else None})
    cap = max(db.scalar(select(ClinicSettings)).max_overbook_per_day - len(opened), 0)
    # Extra patients usually book at short notice, when the chance of a missed visit is close to the average.
    predictor = get_predictor()
    extra_risk = predictor.card["base_rate"] if predictor else 0.18
    result = compare(slots, practitioner.slot_minutes, extra_risk, cap,
                     Costs(data.idle_cost, data.wait_cost, data.overtime_cost))
    result["slots"] = [info[i]["starts_at"] for i in result["slots"]]
    result |= {"day": data.day.isoformat(), "timeline": info, "cap": cap, "already_open": len(opened)}
    row = SimulationRun(practitioner_id=practitioner.id, day=data.day, result=result, created_by=user.id)
    db.add(row)
    db.flush()
    audit.record(db, user, "overbooking.simulate", "practitioner", practitioner.id, day=data.day.isoformat())
    db.commit()
    return {"id": row.id, **result}


@router.post("/overbooking/open", status_code=201)
def open_slots(data: OpenIn, user: User = Depends(overbook_roles), db: Session = Depends(get_db)):
    """Nothing is overbooked until a person approves it, and only slots the simulation recommended."""
    run = db.get(SimulationRun, data.simulation_id)
    if run is None:
        raise HTTPException(404, "Simulation not found")
    recommended, wanted = set(run.result["slots"]), {views.iso(s) for s in data.slots}
    if not wanted <= recommended:
        raise HTTPException(422, "Only recommended times can be opened")
    low, high = clock.day_bounds(run.day)
    opened = set(db.scalars(select(OverbookOpening.starts_at).where(
        OverbookOpening.practitioner_id == run.practitioner_id, OverbookOpening.starts_at >= low,
        OverbookOpening.starts_at < high)))
    fresh = [s for s in data.slots if s not in opened and s > clock.now()]
    if len(opened) + len(fresh) > db.scalar(select(ClinicSettings)).max_overbook_per_day:
        raise HTTPException(409, "The daily overbooking limit is reached")
    for start in fresh:
        db.add(OverbookOpening(practitioner_id=run.practitioner_id, starts_at=start, approved_by=user.id))
    audit.record(db, user, "overbooking.open", "practitioner", run.practitioner_id, count=len(fresh), day=run.day.isoformat())
    db.commit()
    return {"opened": len(fresh)}


# ---------------------------------------------------------------- model and audit

@router.get("/model")
def model(_: User = Depends(admin_only), db: Session = Depends(get_db)):
    predictor = get_predictor()
    if predictor is None:
        raise HTTPException(404, "No model has been trained yet")
    # How the live estimates compare with what happened afterwards.
    rows = db.execute(select(Appointment.risk_band, func.count(), func.avg(Appointment.risk),
                             func.count().filter(Appointment.status == Status.no_show))
                      .where(Appointment.status.in_((Status.completed, Status.no_show)), Appointment.risk.is_not(None))
                      .group_by(Appointment.risk_band)).all()
    live = {band: {"band": band, "visits": n, "predicted": float(avg), "observed": missed / n} for band, n, avg, missed in rows}
    return {**{k: v for k, v in predictor.card.items() if k != "reference"},
            "live": [live[b] for b in ("low", "medium", "high") if b in live]}


@router.get("/audit")
def audit_log(limit: int = Query(80, ge=1, le=200), _: User = Depends(admin_only), db: Session = Depends(get_db)):
    rows = db.scalars(select(AuditLog).options(joinedload(AuditLog.user)).order_by(AuditLog.id.desc()).limit(limit))
    return [{"id": r.id, "who": r.user.full_name if r.user else "System", "role": r.user.role.value if r.user else None,
             "action": r.action, "entity": r.entity, "entity_id": r.entity_id, "detail": r.detail,
             "created_at": views.iso(r.created_at)} for r in rows]
