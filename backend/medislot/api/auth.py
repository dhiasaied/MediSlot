from datetime import date

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, EmailStr, Field, field_validator
from sqlalchemy import select
from sqlalchemy.orm import Session

from .. import clock, security
from ..config import get_settings
from ..db import get_db
from ..models import (
    Appointment,
    ClinicSettings,
    Device,
    NoticeStatus,
    Notification,
    Patient,
    Role,
    User,
    WaitlistEntry,
)
from ..services import audit
from . import views

router = APIRouter(tags=["account"])


class Login(BaseModel):
    email: EmailStr
    password: str = Field(max_length=200)


class Register(BaseModel):
    email: EmailStr
    password: str = Field(min_length=10, max_length=200)
    full_name: str = Field(min_length=2, max_length=120)
    birth_date: date
    phone: str = Field(default="", max_length=40)
    distance_km: float = Field(default=5, ge=0, le=500)

    @field_validator("birth_date")
    @classmethod
    def real_date(cls, value: date):
        if not date(1900, 1, 1) <= value <= clock.today():
            raise ValueError("Enter a valid date of birth")
        return value


class Refresh(BaseModel):
    refresh_token: str


class ProfileUpdate(BaseModel):
    full_name: str | None = Field(default=None, min_length=2, max_length=120)
    phone: str | None = Field(default=None, max_length=40)
    distance_km: float | None = Field(default=None, ge=0, le=500)
    reminders_enabled: bool | None = None


class PasswordChange(BaseModel):
    current: str
    new: str = Field(min_length=10, max_length=200)


class DeviceIn(BaseModel):
    token: str = Field(min_length=10, max_length=400)
    platform: str = Field(max_length=20)


def _session(db: Session, user: User) -> dict:
    refresh = security.issue_refresh(db, user)
    db.commit()
    return {"access_token": security.access_token(user), "refresh_token": refresh, "user": views.user(user)}


@router.get("/clinic")
def clinic(db: Session = Depends(get_db)):
    row = db.scalar(select(ClinicSettings))
    return {"name": row.name if row else "MediSlot", "address": row.address if row else "", "phone": row.phone if row else "",
            "now": views.iso(clock.now()), "timezone": get_settings().timezone,
            "emergency_number": get_settings().emergency_number}


@router.post("/auth/login")
def login(data: Login, request: Request, db: Session = Depends(get_db)):
    email = data.email.lower()
    security.login_limiter.check(f"{request.client.host if request.client else '-'}:{email}")
    user = db.scalar(select(User).where(User.email == email))
    if not security.verify_password(user.password_hash if user else None, data.password) or not user.is_active:
        audit.record(db, None, "auth.refused", "user")
        db.commit()
        raise HTTPException(401, "The email or password is not correct")
    audit.record(db, user, "auth.login", "user", user.id)
    return _session(db, user)


@router.post("/auth/register", status_code=201)
def register(data: Register, request: Request, db: Session = Depends(get_db)):
    """Open to patients only. Staff accounts are created by an administrator."""
    security.login_limiter.check(f"register:{request.client.host if request.client else '-'}")
    email = data.email.lower()
    if db.scalar(select(User.id).where(User.email == email)):
        raise HTTPException(409, "An account already uses this email")
    user = User(email=email, password_hash=security.hash_password(data.password), full_name=data.full_name.strip(),
                role=Role.patient)
    user.patient = Patient(full_name=user.full_name, birth_date=data.birth_date, phone=data.phone, distance_km=data.distance_km)
    db.add(user)
    db.flush()
    audit.record(db, user, "auth.register", "user", user.id)
    return _session(db, user)


@router.post("/auth/refresh")
def refresh(data: Refresh, db: Session = Depends(get_db)):
    return _session(db, security.use_refresh(db, data.refresh_token))


@router.post("/auth/logout", status_code=204)
def logout(user: User = Depends(security.current_user), db: Session = Depends(get_db)):
    security.revoke_all(db, user.id)
    db.query(Device).filter_by(user_id=user.id).delete()
    db.commit()


@router.get("/me")
def me(user: User = Depends(security.current_user)):
    return {**views.user(user), "patient": views.patient(user.patient) if user.patient else None}


@router.patch("/me")
def update_me(data: ProfileUpdate, user: User = Depends(security.current_user), db: Session = Depends(get_db)):
    changes = data.model_dump(exclude_none=True)
    if "full_name" in changes:
        user.full_name = changes["full_name"]
    if user.patient:
        for key, value in changes.items():
            setattr(user.patient, key, value)
        if changes.get("reminders_enabled") is False:
            db.query(Notification).filter_by(user_id=user.id, kind="reminder", status=NoticeStatus.scheduled).update(
                {"status": NoticeStatus.cancelled})
    audit.record(db, user, "profile.update", "user", user.id, fields=sorted(changes))
    db.commit()
    return me(user)


@router.post("/me/password", status_code=204)
def change_password(data: PasswordChange, user: User = Depends(security.current_user), db: Session = Depends(get_db)):
    security.login_limiter.check(f"password:{user.id}")
    if not security.verify_password(user.password_hash, data.current):
        raise HTTPException(403, "The current password is not correct")
    user.password_hash = security.hash_password(data.new)
    security.revoke_all(db, user.id)
    audit.record(db, user, "auth.password", "user", user.id)
    db.commit()


@router.get("/me/export")
def export(user: User = Depends(security.allow(Role.patient)), db: Session = Depends(get_db)):
    """Everything MediSlot stores about the signed-in patient."""
    visits = db.scalars(select(Appointment).where(Appointment.patient_id == user.patient.id)
                        .order_by(Appointment.starts_at)).all()
    entries = db.scalars(select(WaitlistEntry).where(WaitlistEntry.patient_id == user.patient.id)).all()
    audit.record(db, user, "profile.export", "user", user.id)
    db.commit()
    return {"profile": me(user),
            "appointments": [{**views.appointment(a, user), "no_show_estimate": a.risk, "estimate_factors": a.risk_factors,
                              "questionnaire": a.intake.messages if a.intake else []} for a in visits],
            "waiting_list": [views.entry(e, user) for e in entries]}


@router.post("/devices", status_code=204)
def add_device(data: DeviceIn, user: User = Depends(security.current_user), db: Session = Depends(get_db)):
    device = db.scalar(select(Device).where(Device.token == data.token)) or Device(token=data.token)
    device.user_id, device.platform = user.id, data.platform
    db.add(device)
    db.commit()


@router.get("/notifications")
def notifications(user: User = Depends(security.current_user), db: Session = Depends(get_db)):
    rows = db.scalars(select(Notification).where(Notification.user_id == user.id, Notification.status == NoticeStatus.sent)
                      .order_by(Notification.sent_at.desc()).limit(60))
    return [views.notification(n) for n in rows]


@router.post("/notifications/read", status_code=204)
def read_all(user: User = Depends(security.current_user), db: Session = Depends(get_db)):
    db.query(Notification).filter_by(user_id=user.id, read_at=None, status=NoticeStatus.sent).update({"read_at": clock.now()})
    db.commit()
