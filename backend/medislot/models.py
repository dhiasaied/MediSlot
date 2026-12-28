"""Relational model. Clinical free text (questionnaire answers, summaries) is encrypted at rest."""
import enum
import json
from datetime import date, datetime, time

from cryptography.fernet import Fernet
from sqlalchemy import (
    JSON,
    Boolean,
    CheckConstraint,
    Date,
    DateTime,
    Enum,
    Float,
    ForeignKey,
    Index,
    Integer,
    String,
    Text,
    Time,
    func,
    text,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship
from sqlalchemy.types import TypeDecorator

from .config import get_settings
from .db import Base


class EncryptedJSON(TypeDecorator):
    """JSON document stored as a Fernet token (AES-128-CBC with an HMAC)."""

    impl = Text
    cache_ok = True

    def process_bind_param(self, value, dialect):
        if value is None:
            return None
        return Fernet(get_settings().data_key).encrypt(json.dumps(value).encode()).decode()

    def process_result_value(self, value, dialect):
        if value is None:
            return None
        return json.loads(Fernet(get_settings().data_key).decrypt(value.encode()))


class Role(str, enum.Enum):
    patient = "patient"
    reception = "reception"
    nurse = "nurse"
    doctor = "doctor"
    admin = "admin"


class Status(str, enum.Enum):
    booked = "booked"
    confirmed = "confirmed"
    arrived = "arrived"
    completed = "completed"
    no_show = "no_show"
    cancelled = "cancelled"


ACTIVE = (Status.booked, Status.confirmed, Status.arrived)
OPEN = (Status.booked, Status.confirmed)


class Urgency(str, enum.Enum):
    routine = "routine"
    soon = "soon"
    urgent = "urgent"
    emergency = "emergency"

    @property
    def rank(self) -> int:
        return list(Urgency).index(self)


class IntakeStatus(str, enum.Enum):
    in_progress = "in_progress"
    completed = "completed"
    escalated = "escalated"
    reviewed = "reviewed"


class EntryStatus(str, enum.Enum):
    waiting = "waiting"
    offered = "offered"
    fulfilled = "fulfilled"
    withdrawn = "withdrawn"


class OfferStatus(str, enum.Enum):
    pending = "pending"
    accepted = "accepted"
    declined = "declined"
    expired = "expired"


class NoticeStatus(str, enum.Enum):
    scheduled = "scheduled"
    sent = "sent"
    cancelled = "cancelled"


def _enum(cls):
    return Enum(cls, native_enum=False, length=20, values_callable=lambda e: [m.value for m in e])


TS = DateTime(timezone=True)


class User(Base):
    __tablename__ = "users"
    id: Mapped[int] = mapped_column(primary_key=True)
    email: Mapped[str] = mapped_column(String(254), unique=True)
    password_hash: Mapped[str] = mapped_column(String(200))
    full_name: Mapped[str] = mapped_column(String(120))
    role: Mapped[Role] = mapped_column(_enum(Role), index=True)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True)
    created_at: Mapped[datetime] = mapped_column(TS, server_default=func.now())
    patient: Mapped["Patient | None"] = relationship(back_populates="user", uselist=False)
    practitioner: Mapped["Practitioner | None"] = relationship(back_populates="user", uselist=False)


class RefreshToken(Base):
    __tablename__ = "refresh_tokens"
    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    token_hash: Mapped[str] = mapped_column(String(64), unique=True)
    expires_at: Mapped[datetime] = mapped_column(TS)
    revoked_at: Mapped[datetime | None] = mapped_column(TS)


class ClinicSettings(Base):
    __tablename__ = "clinic_settings"
    id: Mapped[int] = mapped_column(primary_key=True)
    name: Mapped[str] = mapped_column(String(120))
    address: Mapped[str] = mapped_column(String(200), default="")
    phone: Mapped[str] = mapped_column(String(40), default="")
    offer_minutes: Mapped[int] = mapped_column(Integer, default=45)
    max_overbook_per_day: Mapped[int] = mapped_column(Integer, default=3)


class Specialty(Base):
    __tablename__ = "specialties"
    id: Mapped[int] = mapped_column(primary_key=True)
    name: Mapped[str] = mapped_column(String(80), unique=True)
    description: Mapped[str] = mapped_column(String(240), default="")
    icon: Mapped[str] = mapped_column(String(30), default="general")


class Practitioner(Base):
    __tablename__ = "practitioners"
    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"), unique=True)
    specialty_id: Mapped[int] = mapped_column(ForeignKey("specialties.id"), index=True)
    full_name: Mapped[str] = mapped_column(String(120))
    bio: Mapped[str] = mapped_column(String(500), default="")
    room: Mapped[str] = mapped_column(String(30), default="")
    slot_minutes: Mapped[int] = mapped_column(Integer, default=30)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True)
    user: Mapped[User | None] = relationship(back_populates="practitioner")
    specialty: Mapped[Specialty] = relationship(lazy="joined")
    rules: Mapped[list["ScheduleRule"]] = relationship(cascade="all, delete-orphan", order_by="ScheduleRule.weekday")
    time_off: Mapped[list["TimeOff"]] = relationship(cascade="all, delete-orphan", order_by="TimeOff.starts_at")


class ScheduleRule(Base):
    __tablename__ = "schedule_rules"
    __table_args__ = (CheckConstraint("weekday between 0 and 6"), CheckConstraint("start_time < end_time"))
    id: Mapped[int] = mapped_column(primary_key=True)
    practitioner_id: Mapped[int] = mapped_column(ForeignKey("practitioners.id", ondelete="CASCADE"), index=True)
    weekday: Mapped[int] = mapped_column(Integer)  # Monday is 0
    start_time: Mapped[time] = mapped_column(Time)
    end_time: Mapped[time] = mapped_column(Time)


class TimeOff(Base):
    __tablename__ = "time_off"
    __table_args__ = (CheckConstraint("starts_at < ends_at"),)
    id: Mapped[int] = mapped_column(primary_key=True)
    practitioner_id: Mapped[int] = mapped_column(ForeignKey("practitioners.id", ondelete="CASCADE"), index=True)
    starts_at: Mapped[datetime] = mapped_column(TS)
    ends_at: Mapped[datetime] = mapped_column(TS)
    reason: Mapped[str] = mapped_column(String(120), default="")


class Patient(Base):
    __tablename__ = "patients"
    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"), unique=True)
    full_name: Mapped[str] = mapped_column(String(120), index=True)
    birth_date: Mapped[date] = mapped_column(Date)
    phone: Mapped[str] = mapped_column(String(40), default="")
    distance_km: Mapped[float] = mapped_column(Float, default=5.0)
    reminders_enabled: Mapped[bool] = mapped_column(Boolean, default=True)
    created_at: Mapped[datetime] = mapped_column(TS, server_default=func.now())
    user: Mapped[User | None] = relationship(back_populates="patient")


class Appointment(Base):
    __tablename__ = "appointments"
    # Double booking is refused by the database itself, not only by application code.
    __table_args__ = (
        Index("uq_active_slot", "practitioner_id", "starts_at", "is_overbook", unique=True,
              postgresql_where=text("status in ('booked','confirmed','arrived')")),
        Index("ix_appointments_day", "starts_at", "practitioner_id"),
        CheckConstraint("starts_at < ends_at"),
    )
    id: Mapped[int] = mapped_column(primary_key=True)
    patient_id: Mapped[int] = mapped_column(ForeignKey("patients.id", ondelete="CASCADE"), index=True)
    practitioner_id: Mapped[int] = mapped_column(ForeignKey("practitioners.id"), index=True)
    starts_at: Mapped[datetime] = mapped_column(TS)
    ends_at: Mapped[datetime] = mapped_column(TS)
    status: Mapped[Status] = mapped_column(_enum(Status), default=Status.booked, index=True)
    is_overbook: Mapped[bool] = mapped_column(Boolean, default=False)
    visit_type: Mapped[str] = mapped_column(String(30), default="follow_up")
    source: Mapped[str] = mapped_column(String(20), default="patient")
    reschedules: Mapped[int] = mapped_column(Integer, default=0)
    booked_at: Mapped[datetime] = mapped_column(TS, server_default=func.now())
    confirmed_at: Mapped[datetime | None] = mapped_column(TS)
    cancelled_at: Mapped[datetime | None] = mapped_column(TS)
    risk: Mapped[float | None] = mapped_column(Float)
    risk_band: Mapped[str | None] = mapped_column(String(10))
    risk_factors: Mapped[list | None] = mapped_column(JSON)
    model_version: Mapped[str | None] = mapped_column(String(40))
    patient: Mapped[Patient] = relationship(lazy="joined")
    practitioner: Mapped[Practitioner] = relationship(lazy="joined")
    intake: Mapped["Intake | None"] = relationship(back_populates="appointment", uselist=False,
                                                   cascade="all, delete-orphan")


class OverbookOpening(Base):
    """A second place in one slot, opened by staff after looking at a simulation."""

    __tablename__ = "overbook_openings"
    __table_args__ = (Index("uq_opening", "practitioner_id", "starts_at", unique=True),)
    id: Mapped[int] = mapped_column(primary_key=True)
    practitioner_id: Mapped[int] = mapped_column(ForeignKey("practitioners.id", ondelete="CASCADE"))
    starts_at: Mapped[datetime] = mapped_column(TS)
    approved_by: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"))
    created_at: Mapped[datetime] = mapped_column(TS, server_default=func.now())


class WaitlistEntry(Base):
    __tablename__ = "waitlist_entries"
    id: Mapped[int] = mapped_column(primary_key=True)
    patient_id: Mapped[int] = mapped_column(ForeignKey("patients.id", ondelete="CASCADE"), index=True)
    specialty_id: Mapped[int] = mapped_column(ForeignKey("specialties.id"), index=True)
    practitioner_id: Mapped[int | None] = mapped_column(ForeignKey("practitioners.id"))
    appointment_id: Mapped[int | None] = mapped_column(ForeignKey("appointments.id", ondelete="SET NULL"))
    earliest: Mapped[date] = mapped_column(Date)
    latest: Mapped[date] = mapped_column(Date)
    day_part: Mapped[str] = mapped_column(String(10), default="any")
    auto_book: Mapped[bool] = mapped_column(Boolean, default=False)
    priority: Mapped[int] = mapped_column(Integer, default=0)  # raised by staff only
    status: Mapped[EntryStatus] = mapped_column(_enum(EntryStatus), default=EntryStatus.waiting, index=True)
    created_at: Mapped[datetime] = mapped_column(TS, server_default=func.now())
    patient: Mapped[Patient] = relationship(lazy="joined")
    specialty: Mapped[Specialty] = relationship(lazy="joined")
    practitioner: Mapped[Practitioner | None] = relationship(lazy="joined")


class SlotOffer(Base):
    __tablename__ = "slot_offers"
    __table_args__ = (
        Index("uq_pending_offer", "practitioner_id", "starts_at", unique=True,
              postgresql_where=text("status = 'pending'")),
    )
    id: Mapped[int] = mapped_column(primary_key=True)
    entry_id: Mapped[int] = mapped_column(ForeignKey("waitlist_entries.id", ondelete="CASCADE"), index=True)
    practitioner_id: Mapped[int] = mapped_column(ForeignKey("practitioners.id"))
    starts_at: Mapped[datetime] = mapped_column(TS)
    ends_at: Mapped[datetime] = mapped_column(TS)
    status: Mapped[OfferStatus] = mapped_column(_enum(OfferStatus), default=OfferStatus.pending, index=True)
    score: Mapped[float] = mapped_column(Float)
    expires_at: Mapped[datetime] = mapped_column(TS)
    created_at: Mapped[datetime] = mapped_column(TS, server_default=func.now())
    entry: Mapped[WaitlistEntry] = relationship(lazy="joined")
    practitioner: Mapped[Practitioner] = relationship(lazy="joined")


class AgentRun(Base):
    """What an agent observed, decided and did, so staff can audit it."""

    __tablename__ = "agent_runs"
    id: Mapped[int] = mapped_column(primary_key=True)
    agent: Mapped[str] = mapped_column(String(30), index=True)
    trigger: Mapped[str] = mapped_column(String(120))
    outcome: Mapped[str] = mapped_column(String(200), default="")
    steps: Mapped[list] = mapped_column(JSON, default=list)
    created_at: Mapped[datetime] = mapped_column(TS, server_default=func.now(), index=True)


class Intake(Base):
    __tablename__ = "intakes"
    id: Mapped[int] = mapped_column(primary_key=True)
    appointment_id: Mapped[int] = mapped_column(ForeignKey("appointments.id", ondelete="CASCADE"), unique=True)
    status: Mapped[IntakeStatus] = mapped_column(_enum(IntakeStatus), default=IntakeStatus.in_progress, index=True)
    messages: Mapped[list] = mapped_column(EncryptedJSON, default=list)
    answers: Mapped[dict] = mapped_column(EncryptedJSON, default=dict)
    summary: Mapped[dict | None] = mapped_column(EncryptedJSON)
    urgency: Mapped[Urgency | None] = mapped_column(_enum(Urgency))
    confidence: Mapped[float | None] = mapped_column(Float)
    reasons: Mapped[list | None] = mapped_column(EncryptedJSON)
    needs_human: Mapped[bool] = mapped_column(Boolean, default=False, index=True)
    final_urgency: Mapped[Urgency | None] = mapped_column(_enum(Urgency))
    review_note: Mapped[dict | None] = mapped_column(EncryptedJSON)
    reviewed_by: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"))
    reviewed_at: Mapped[datetime | None] = mapped_column(TS)
    started_at: Mapped[datetime] = mapped_column(TS, server_default=func.now())
    finished_at: Mapped[datetime | None] = mapped_column(TS)
    appointment: Mapped[Appointment] = relationship(back_populates="intake", lazy="joined")
    reviewer: Mapped[User | None] = relationship()


class Notification(Base):
    __tablename__ = "notifications"
    __table_args__ = (Index("ix_notifications_due", "status", "scheduled_for"),)
    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    appointment_id: Mapped[int | None] = mapped_column(ForeignKey("appointments.id", ondelete="CASCADE"), index=True)
    kind: Mapped[str] = mapped_column(String(30))
    title: Mapped[str] = mapped_column(String(120))
    body: Mapped[str] = mapped_column(String(400))
    asks_confirmation: Mapped[bool] = mapped_column(Boolean, default=False)
    status: Mapped[NoticeStatus] = mapped_column(_enum(NoticeStatus), default=NoticeStatus.scheduled)
    scheduled_for: Mapped[datetime] = mapped_column(TS)
    sent_at: Mapped[datetime | None] = mapped_column(TS)
    read_at: Mapped[datetime | None] = mapped_column(TS)
    push_result: Mapped[str | None] = mapped_column(String(80))


class Device(Base):
    __tablename__ = "devices"
    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    token: Mapped[str] = mapped_column(String(400), unique=True)
    platform: Mapped[str] = mapped_column(String(20))


class SimulationRun(Base):
    __tablename__ = "simulation_runs"
    id: Mapped[int] = mapped_column(primary_key=True)
    practitioner_id: Mapped[int] = mapped_column(ForeignKey("practitioners.id", ondelete="CASCADE"))
    day: Mapped[date] = mapped_column(Date)
    result: Mapped[dict] = mapped_column(JSON)
    created_by: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"))
    created_at: Mapped[datetime] = mapped_column(TS, server_default=func.now())


class AuditLog(Base):
    __tablename__ = "audit_log"
    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"), index=True)
    action: Mapped[str] = mapped_column(String(60), index=True)
    entity: Mapped[str] = mapped_column(String(40))
    entity_id: Mapped[int | None] = mapped_column(Integer)
    detail: Mapped[dict | None] = mapped_column(JSON)
    created_at: Mapped[datetime] = mapped_column(TS, server_default=func.now(), index=True)
    user: Mapped[User | None] = relationship()
