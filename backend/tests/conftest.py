"""Runs against a real PostgreSQL server that belongs to the tests only."""
import os
from datetime import date, datetime, time, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

import pytest

ROOT = Path(__file__).resolve().parent.parent
DATABASE = os.environ.get("MEDISLOT_TEST_DATABASE_URL")
if DATABASE is None:
    from medislot import devdb
    DATABASE = devdb.start(ROOT / ".pgtest", 5434, "medislot_test", durable=False)
os.environ.update(MEDISLOT_ENVIRONMENT="test", MEDISLOT_DATABASE_URL=DATABASE, MEDISLOT_WORKER_ENABLED="false",
                  MEDISLOT_LLM_PROVIDER="off", MEDISLOT_FIREBASE_CREDENTIALS="", MEDISLOT_TIMEZONE="Africa/Tunis",
                  MEDISLOT_MODEL_DIR=str(ROOT / ".pgtest" / "model"))

from alembic import command  # noqa: E402
from alembic.config import Config  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402
from sqlalchemy import text  # noqa: E402

from medislot import clock, security  # noqa: E402
from medislot.config import get_settings  # noqa: E402
from medislot.db import Base, SessionLocal, engine  # noqa: E402
from medislot.main import app  # noqa: E402
from medislot.ml.train import train  # noqa: E402
from medislot.models import ClinicSettings, Patient, Practitioner, Role, ScheduleRule, Specialty, User  # noqa: E402

ZONE = ZoneInfo("Africa/Tunis")
MONDAY = date(2027, 3, 1)
PASSWORD = "medislot-test"
PASSWORD_HASH = security.hash_password(PASSWORD)


def at(hour: int, minute: int = 0, day: int = 0) -> datetime:
    """A moment counted from the Monday on which every test takes place."""
    return datetime.combine(MONDAY + timedelta(days=day), time(hour, minute), tzinfo=ZONE)


@pytest.fixture(scope="session", autouse=True)
def prepared():
    with engine.begin() as db:
        db.execute(text("drop schema public cascade; create schema public"))
    config = Config(str(ROOT / "alembic.ini"))
    config.set_main_option("script_location", str(ROOT / "migrations"))
    command.upgrade(config, "head")
    if not (get_settings().model_dir / "no_show.joblib").exists():
        train(patients=700, track=False)
    yield


class Time:
    def __init__(self):
        self.value = at(7)

    def set(self, value: datetime):
        self.value = value


@pytest.fixture(autouse=True)
def now(monkeypatch):
    frozen = Time()
    monkeypatch.setattr(clock, "now", lambda: frozen.value)
    return frozen


class Clinic:
    """The people of a small clinic, and one call helper per person."""

    def __init__(self, client: TestClient):
        self.client = client
        with SessionLocal() as db:
            db.add(ClinicSettings(name="Test clinic", offer_minutes=45, max_overbook_per_day=2))
            general, heart = Specialty(name="General medicine"), Specialty(name="Cardiology")
            self.users = {}
            for key, role in dict(admin=Role.admin, reception=Role.reception, nurse=Role.nurse, doctor=Role.doctor,
                                  cardio=Role.doctor, lina=Role.patient, omar=Role.patient, sara=Role.patient).items():
                user = User(email=f"{key}@medislot.example", password_hash=PASSWORD_HASH, full_name=key.title(), role=role,
                            is_active=True)
                if role == Role.patient:
                    user.patient = Patient(full_name=user.full_name, birth_date=date(1990, 5, 1), phone="+216 00 000 000")
                self.users[key] = user
                db.add(user)
            for key, specialty in (("doctor", general), ("cardio", heart)):
                db.add(Practitioner(full_name=f"Dr {key.title()}", specialty=specialty, slot_minutes=30, user=self.users[key],
                                    rules=[ScheduleRule(weekday=d, start_time=a, end_time=b) for d in range(5)
                                           for a, b in ((time(9), time(12)), (time(14), time(17)))]))
            db.commit()
            self.ids = {k: u.id for k, u in self.users.items()}
            self.patient = {k: u.patient.id for k, u in self.users.items() if u.patient}
            self.practitioner = {k: self.users[k].practitioner.id for k in ("doctor", "cardio")}
            self.specialty = {"general": general.id, "cardiology": heart.id}
            self.tokens = {k: security.access_token(u) for k, u in self.users.items()}

    def call(self, who: str | None, method: str, path: str, body=None, status: int | None = 200, **params):
        headers = {"Authorization": f"Bearer {self.tokens[who]}"} if who else {}
        reply = self.client.request(method, f"/api{path}", json=body, params=params, headers=headers)
        if status is not None:
            assert reply.status_code == status, f"{method} {path} as {who}: {reply.status_code} {reply.text}"
        return reply.json() if reply.content else None

    def book(self, who: str, start: datetime, doctor: str = "doctor", status: int = 201, **extra):
        return self.call(who, "POST", "/appointments", {"practitioner_id": self.practitioner[doctor],
                                                        "starts_at": start.isoformat(), **extra}, status=status)

    def wait(self, who: str, status: int = 201, **extra):
        body = {"specialty_id": self.specialty["general"], "earliest": MONDAY.isoformat(),
                "latest": (MONDAY + timedelta(days=20)).isoformat(), **extra}
        return self.call(who, "POST", "/waitlist", body, status=status)

    def answer(self, who: str, visit: int, answers: dict) -> dict:
        """Answers the questionnaire until it stops asking or the given answers run out."""
        state = self.call(who, "POST", f"/appointments/{visit}/intake")
        while state["question"] and state["question"]["key"] in answers:
            key = state["question"]["key"]
            state = self.call(who, "POST", f"/appointments/{visit}/intake/answer", {"key": key, "value": answers[key]})
        return state


@pytest.fixture
def clinic():
    with engine.begin() as db:
        db.execute(text(f"truncate {', '.join(t.name for t in Base.metadata.sorted_tables)} restart identity cascade"))
    security.login_limiter.hits.clear()
    return Clinic(TestClient(app))


@pytest.fixture
def db():
    with SessionLocal() as session:
        yield session


CALM = {"consent": "Yes, let's start", "reason": "My knee hurts since Sunday", "red_flags": ["None of these"],
        "onset": "1 to 4 weeks ago", "severity": 3, "trend": "About the same", "follow_up": "Not much", "medicines": "",
        "allergies": "Penicillin", "conditions": "", "question": "Can I keep running?"}
