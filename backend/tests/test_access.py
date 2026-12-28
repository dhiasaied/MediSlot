"""Sign-in, sessions and what each role may see."""
from datetime import timedelta

import pytest
from conftest import CALM, PASSWORD, at
from sqlalchemy import select, text

from medislot.config import DEV_DATA_KEY, DEV_SECRET, Settings
from medislot.models import AuditLog


def login(clinic, email="lina@medislot.example", password=PASSWORD, status=200):
    return clinic.call(None, "POST", "/auth/login", {"email": email, "password": password}, status=status)


def test_login_does_not_reveal_which_accounts_exist(clinic):
    wrong = login(clinic, password="not-the-password", status=401)
    unknown = login(clinic, email="nobody@medislot.example", status=401)
    assert wrong == unknown


def test_login_is_rate_limited(clinic):
    for _ in range(8):
        login(clinic, password="wrong-password", status=401)
    login(clinic, status=429)


def test_refresh_token_works_once_and_a_replay_ends_every_session(clinic):
    first = login(clinic)["refresh_token"]
    second = clinic.call(None, "POST", "/auth/refresh", {"refresh_token": first})["refresh_token"]
    clinic.call(None, "POST", "/auth/refresh", {"refresh_token": first}, status=401)
    clinic.call(None, "POST", "/auth/refresh", {"refresh_token": second}, status=401)


def test_refresh_token_expires(clinic, now):
    token = login(clinic)["refresh_token"]
    now.set(at(7) + timedelta(days=15))
    clinic.call(None, "POST", "/auth/refresh", {"refresh_token": token}, status=401)


def test_a_disabled_account_loses_access_at_once(clinic):
    clinic.call("admin", "PATCH", f"/staff/{clinic.ids['reception']}", {"is_active": False})
    clinic.call("reception", "GET", "/board", status=401)


def test_registration_only_creates_patients(clinic):
    body = {"email": "new@medislot.example", "password": "a-long-password", "full_name": "New Person",
            "birth_date": "1991-02-03", "role": "admin"}
    made = clinic.call(None, "POST", "/auth/register", body, status=201)
    assert made["user"]["role"] == "patient"
    clinic.call(None, "POST", "/auth/register", body, status=409)
    clinic.call(None, "POST", "/auth/register", {**body, "email": "b@medislot.example", "password": "short"}, status=422)


READS = {
    "/board": {"reception", "nurse", "doctor", "admin"},
    "/overview": {"reception", "nurse", "doctor", "admin"},
    "/patients": {"reception", "nurse", "doctor", "admin"},
    "/triage": {"nurse", "doctor"},
    "/reminders": {"reception", "nurse", "admin"},
    "/reminders/call-list": {"reception", "nurse", "admin"},
    "/agents/runs": {"reception", "nurse", "admin"},
    "/waitlist": {"reception", "nurse", "admin", "lina"},
    "/offers": {"reception", "nurse", "admin", "lina"},
    "/schedules": {"reception", "nurse", "admin"},
    "/staff": {"admin"}, "/settings": {"admin"}, "/model": {"admin"}, "/audit": {"admin"},
}


@pytest.mark.parametrize("path", READS)
def test_each_page_opens_only_for_its_roles(clinic, path):
    clinic.call(None, "GET", path, status=401)
    for who in ("reception", "nurse", "doctor", "admin", "lina"):
        clinic.call(who, "GET", path, status=200 if who in READS[path] else 403)


def test_patients_never_reach_each_other(clinic):
    visit = clinic.book("lina", at(9, day=2))["id"]
    clinic.call("omar", "GET", f"/appointments/{visit}", status=404)
    for action, body in (("cancel", None), ("confirm", None), ("reschedule", {"starts_at": at(10, day=2).isoformat()}),
                         ("intake", None)):
        clinic.call("omar", "POST", f"/appointments/{visit}/{action}", body, status=404)
    assert clinic.call("omar", "GET", "/appointments", patient_id=clinic.patient["lina"]) == []


def test_doctors_only_see_their_own_visits(clinic):
    visit = clinic.book("lina", at(9, day=2))["id"]
    assert clinic.call("doctor", "GET", f"/appointments/{visit}")["patient"]["full_name"] == "Lina"
    clinic.call("cardio", "GET", f"/appointments/{visit}", status=404)
    clinic.call("cardio", "GET", f"/appointments/{visit}/intake", status=404)
    assert [lane["practitioner"]["full_name"] for lane in clinic.call("cardio", "GET", "/board")["lanes"]] == ["Dr Cardio"]
    assert clinic.call("cardio", "GET", "/patients")["total"] == 0


def test_the_front_desk_sees_urgency_but_not_the_answers(clinic):
    visit = clinic.book("lina", at(9, day=2))["id"]
    clinic.answer("lina", visit, CALM)
    seen = clinic.call("reception", "GET", f"/appointments/{visit}")
    assert seen["intake"]["urgency"] == "routine" and "knee" not in str(seen)
    clinic.call("reception", "GET", f"/appointments/{visit}/intake", status=403)
    clinic.call("admin", "GET", f"/appointments/{visit}/intake", status=403)
    assert "knee" in str(clinic.call("doctor", "GET", f"/appointments/{visit}/intake")["summary"])


def test_patients_do_not_see_estimates_in_the_app_but_can_export_them(clinic):
    visit = clinic.book("lina", at(9, day=2))
    assert not {"risk", "risk_band", "risk_factors"} & set(visit)
    assert "urgency" not in clinic.answer("lina", visit["id"], CALM)
    export = clinic.call("lina", "GET", "/me/export")
    assert export["appointments"][0]["no_show_estimate"] is not None


def test_clinical_text_is_encrypted_in_the_database(clinic, db):
    visit = clinic.book("lina", at(9, day=2))["id"]
    clinic.answer("lina", visit, CALM)
    raw = db.execute(text("select messages, answers, summary, reasons from intakes")).one()
    assert all(value.startswith("gAAAA") for value in raw)
    assert "knee" not in str(raw)


def test_the_audit_log_records_reads_without_clinical_text(clinic, db):
    visit = clinic.book("lina", at(9, day=2))["id"]
    clinic.answer("lina", visit, CALM)
    clinic.call("doctor", "GET", f"/appointments/{visit}/intake")
    rows = db.scalars(select(AuditLog)).all()
    assert ("intake.read", clinic.ids["doctor"]) in {(r.action, r.user_id) for r in rows}
    assert "knee" not in str([r.detail for r in rows])


def test_an_administrator_cannot_lock_themself_out(clinic):
    clinic.call("admin", "PATCH", f"/staff/{clinic.ids['admin']}", {"is_active": False}, status=409)


def test_production_refuses_development_secrets():
    with pytest.raises(ValueError):
        Settings(environment="production", secret_key=DEV_SECRET, data_key=DEV_DATA_KEY)
