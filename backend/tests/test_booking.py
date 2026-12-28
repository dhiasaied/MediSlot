"""Slots, bookings, reminders and overbooking."""
from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta

import pytest
from conftest import CALM, MONDAY, at
from sqlalchemy import select

from medislot import clock
from medislot.agents import reminders
from medislot.ml.simulation import Slot, compare
from medislot.models import Appointment, NoticeStatus, Notification
from medislot.worker import tick


def free(clinic, day=0, doctor="doctor"):
    days = clinic.call("lina", "GET", f"/practitioners/{clinic.practitioner[doctor]}/slots",
                       start=(MONDAY + timedelta(days=day)).isoformat(), days=1)
    return [s["starts_at"][11:16] for s in days[0]["slots"] if s["available"]]


def test_the_day_follows_the_schedule(clinic, now):
    assert len(free(clinic)) == 12 and free(clinic)[0] == "09:00"
    assert free(clinic, day=5) == []
    now.set(at(10, 10))
    assert free(clinic)[0] == "10:30"


def test_booking_takes_the_slot_and_scores_it(clinic):
    clinic.book("lina", at(9))
    assert "09:00" not in free(clinic)
    seen = clinic.call("reception", "GET", "/appointments")[0]
    assert 0 < seen["risk"] < 1 and seen["risk_band"] in ("low", "medium", "high")


@pytest.mark.parametrize("when,status", [(at(9, 10), 422), (at(12, 30), 422), (at(9, day=5), 422), (at(9, day=-7), 409)])
def test_only_real_future_slots_can_be_booked(clinic, when, status):
    clinic.book("lina", when, status=status)


def test_two_people_cannot_take_the_same_slot(clinic):
    def attempt(who):
        return clinic.client.post("/api/appointments", headers={"Authorization": f"Bearer {clinic.tokens[who]}"}, json={
            "practitioner_id": clinic.practitioner["doctor"], "starts_at": at(9, day=1).isoformat()}).status_code

    with ThreadPoolExecutor(3) as pool:
        assert sorted(pool.map(attempt, ("lina", "omar", "sara"))) == [201, 409, 409]


def test_one_person_cannot_be_in_two_places(clinic):
    clinic.book("lina", at(9))
    clinic.book("lina", at(9), doctor="cardio", status=409)


def test_moving_a_visit_frees_the_old_slot(clinic):
    visit = clinic.book("lina", at(9))["id"]
    moved = clinic.call("lina", "POST", f"/appointments/{visit}/reschedule", {"starts_at": at(15).isoformat()})
    assert moved["starts_at"][11:16] == "15:00" and moved["reschedules"] == 1
    assert "09:00" in free(clinic) and "15:00" not in free(clinic)


def test_a_started_visit_cannot_be_changed(clinic, now):
    visit = clinic.book("lina", at(9))["id"]
    now.set(at(9, 5))
    clinic.call("lina", "POST", f"/appointments/{visit}/cancel", status=409)


def test_the_day_of_the_visit(clinic, now):
    visit = clinic.book("lina", at(9))["id"]
    later = clinic.book("omar", at(9, day=1))["id"]

    def mark(vid, status, code=200, who="reception"):
        return clinic.call(who, "POST", f"/appointments/{vid}/outcome", {"status": status}, status=code)

    mark(visit, "no_show", 409)
    mark(later, "arrived", 409)
    mark(visit, "completed", 409)
    mark(visit, "arrived", 403, who="lina")
    mark(visit, "arrived")
    now.set(at(9, 30))
    assert mark(visit, "completed", who="doctor")["status"] == "completed"


def test_absences_close_the_day_and_protect_booked_visits(clinic):
    path = f"/schedules/{clinic.practitioner['doctor']}/time-off"
    body = {"starts_at": at(0, day=1).isoformat(), "ends_at": at(0, day=2).isoformat()}
    visit = clinic.book("lina", at(9, day=1))["id"]
    clinic.call("admin", "POST", path, body, status=409)
    clinic.call("lina", "POST", f"/appointments/{visit}/cancel")
    clinic.call("admin", "POST", path, body, status=201)
    assert free(clinic, day=1) == [] and len(free(clinic, day=2)) == 12


def test_schedule_edits_keep_existing_visits_on_the_board(clinic):
    clinic.book("lina", at(15, day=1))
    row = clinic.call("admin", "GET", "/schedules")[1]
    body = {"full_name": row["full_name"], "specialty_id": row["specialty"]["id"], "user_id": row["user_id"], "slot_minutes": 30,
            "rules": [{"weekday": 1, "start_time": "09:00", "end_time": "12:00"}]}
    clinic.call("admin", "PUT", f"/schedules/{row['id']}", body)
    lanes = clinic.call("reception", "GET", "/board", day=(MONDAY + timedelta(days=1)).isoformat())["lanes"]
    slots = next(lane for lane in lanes if lane["practitioner"]["id"] == row["id"])["slots"]
    assert slots[-1]["starts_at"][11:16] == "15:00" and slots[-1]["appointments"][0]["patient"]["full_name"] == "Lina"
    overlap = [{"weekday": 1, "start_time": "09:00", "end_time": "12:00"}, {"weekday": 1, "start_time": "11:00", "end_time": "13:00"}]
    clinic.call("admin", "PUT", f"/schedules/{row['id']}", {**body, "rules": overlap}, status=422)


# ---------------------------------------------------------------- reminders

def planned(db, visit):
    return db.scalars(select(Notification).where(Notification.appointment_id == visit, Notification.status == NoticeStatus.scheduled)
                      .order_by(Notification.scheduled_for)).all()


@pytest.mark.parametrize("band,count,asks", [("low", 1, 0), ("medium", 2, 2), ("high", 4, 3)])
def test_the_plan_follows_the_estimate(clinic, db, band, count, asks):
    visit = db.get(Appointment, clinic.book("lina", at(11, day=10))["id"])
    reminders.cancel(db, visit)
    visit.risk_band = band
    reminders.plan(db, visit)
    db.flush()
    rows = planned(db, visit.id)
    assert (len(rows), sum(r.asks_confirmation for r in rows)) == (count, asks)


@pytest.mark.parametrize("hour,expected", [(23, (20, 30, 0)), (6, (20, 30, -1)), (12, (12, 0, 0))])
def test_nothing_is_sent_at_night(hour, expected):
    moved = clock.local(reminders.outside_quiet_hours(at(hour, day=3)))
    assert (moved.hour, moved.minute, (moved.date() - at(hour, day=3).date()).days) == expected


def test_confirming_keeps_one_last_reminder(clinic, db):
    row = db.get(Appointment, clinic.book("lina", at(11, day=10))["id"])
    reminders.cancel(db, row)
    row.risk_band = "high"
    reminders.plan(db, row)
    db.commit()
    clinic.call("lina", "POST", f"/appointments/{row.id}/confirm")
    db.expire_all()
    rows = planned(db, row.id)
    assert len(rows) == 1 and not rows[0].asks_confirmation


def test_the_worker_sends_due_reminders_and_skips_cancelled_visits(clinic, now):
    kept, dropped = clinic.book("lina", at(11, day=3))["id"], clinic.book("omar", at(11, 30, day=3))["id"]
    clinic.call("omar", "POST", f"/appointments/{dropped}/cancel")
    now.set(at(11, 5, day=2))
    assert tick()["reminders"] >= 1
    inbox = clinic.call("lina", "GET", "/notifications")
    assert inbox[0]["appointment_id"] == kept
    assert clinic.call("omar", "GET", "/notifications") == []
    assert tick()["reminders"] == 0


def test_turning_reminders_off_is_respected(clinic, db):
    clinic.call("lina", "PATCH", "/me", {"reminders_enabled": False})
    assert planned(db, clinic.book("lina", at(11, day=10))["id"]) == []


# ---------------------------------------------------------------- overbooking

def test_a_safe_day_is_never_overbooked():
    slots = [Slot(i * 30, 0.02) for i in range(12)]
    assert compare(slots, 30, 0.17, cap=3)["slots"] == []


def test_a_risky_day_is_overbooked_within_the_limit_and_costs_less():
    slots = [Slot(i * 30, 0.6 if i in (2, 5, 8) else 0.1, protected=i == 5) for i in range(12)]
    result = compare(slots, 30, 0.17, cap=2)
    assert result["slots"] and 5 not in result["slots"] and len(result["slots"]) <= 2
    assert result["policies"]["recommended"]["cost"] < result["policies"]["none"]["cost"]


def test_second_places_need_approval_and_a_recommendation(clinic, db):
    for i, who in enumerate(("lina", "omar", "sara")):
        clinic.book(who, at(9, 30 * (i % 2), day=1) if i < 2 else at(10, day=1))
    for row in db.scalars(select(Appointment)):
        row.risk, row.risk_band = 0.85, "high"
    db.commit()
    day = (MONDAY + timedelta(days=1)).isoformat()
    body = {"practitioner_id": clinic.practitioner["doctor"], "day": day}
    clinic.call("nurse", "POST", "/overbooking/simulate", body, status=403)
    result = clinic.call("reception", "POST", "/overbooking/simulate", body)
    assert result["slots"]
    assert "09:00" not in free(clinic, day=1)  # simulating changes nothing
    other = {"simulation_id": result["id"], "slots": [at(16, day=1).isoformat()]}
    clinic.call("reception", "POST", "/overbooking/open", other, status=422)
    clinic.call("reception", "POST", "/overbooking/open", {"simulation_id": result["id"], "slots": result["slots"]}, status=201)
    opened = result["slots"][0]
    assert opened[11:16] in free(clinic, day=1)
    guest = clinic.call("admin", "POST", "/patients", {"full_name": "Second Place", "birth_date": "1980-01-01"}, status=201)["id"]
    booked = clinic.call("reception", "POST", "/appointments", {
        "practitioner_id": body["practitioner_id"], "starts_at": opened, "patient_id": guest}, status=201)
    assert booked["is_overbook"] and opened[11:16] not in free(clinic, day=1)


def test_urgent_visits_are_protected_from_overbooking(clinic, db):
    visit = clinic.book("lina", at(9, day=1))["id"]
    clinic.answer("lina", visit, {**CALM, "severity": 9})
    result = clinic.call("admin", "POST", "/overbooking/simulate", {
        "practitioner_id": clinic.practitioner["doctor"], "day": (MONDAY + timedelta(days=1)).isoformat()})
    assert result["timeline"][0]["blocked"] == "urgent visit"
