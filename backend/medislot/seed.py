"""Fills an empty database with a fictional clinic. Every person, contact and visit is invented.

    python -m medislot.seed            does nothing when data already exists
    python -m medislot.seed --reset    deletes everything first (refused in production)
"""
import argparse
from datetime import date, time, timedelta

import numpy as np
from sqlalchemy import func, select

from . import clock
from .agents import intake, reminders
from .config import get_settings
from .db import Base, SessionLocal, engine
from .ml import features
from .ml.predictor import get_predictor
from .ml.synthetic import true_probability
from .models import (
    AgentRun,
    Appointment,
    ClinicSettings,
    EntryStatus,
    Notification,
    Patient,
    Practitioner,
    Role,
    ScheduleRule,
    Specialty,
    Status,
    User,
    WaitlistEntry,
)
from .security import hash_password
from .services import booking, scheduling

DEMO_PASSWORD = "medislot-demo"

SPECIALTIES = [
    ("General practice", "Everyday care, check-ups and referrals", "general"),
    ("Cardiology", "Heart and blood pressure follow-up", "heart"),
    ("Dermatology", "Skin, hair and nails", "skin"),
    ("Paediatrics", "Care from birth to sixteen", "child"),
    ("Physiotherapy", "Movement and recovery after injury", "motion"),
]
PRACTITIONERS = [
    ("Dr Salma Ferjani", 0, "Family doctor. Follows long-term conditions and yearly check-ups.", "Room 1", 30, "doctor@medislot.example"),
    ("Dr Karim Belhadj", 0, "Family doctor with an interest in preventive care.", "Room 2", 30, None),
    ("Dr Ines Khelifi", 1, "Cardiologist. Blood pressure follow-up and heart check-ups.", "Room 4", 30, "cardio@medislot.example"),
    ("Dr Youssef Trabelsi", 2, "Dermatologist. Skin checks for all ages.", "Room 5", 20, None),
    ("Dr Amira Zouari", 3, "Paediatrician. Growth, vaccines and everyday questions.", "Room 3", 30, None),
    ("Mehdi Gharbi", 4, "Physiotherapist. Back, knee and shoulder recovery.", "Studio", 40, None),
]
FIRST = ("Amine Nour Rania Sami Leila Omar Hana Walid Yasmine Bilel Mariem Tarek Olfa Nabil Sirine Hatem Dorra Aziz Emna "
         "Fares Asma Ridha Lina Skander Wafa Anis Farah Moez Rim Zied").split()
LAST = ("Ben Salah,Mansouri,Jaziri,Cherif,Haddad,Ayari,Dridi,Guesmi,Kallel,Mejri,Oueslati,Riahi,Sassi,Tlili,Zaidi,"
        "Baccar,Chaabane,Ellouze,Fakhfakh,Hamdi").split(",")


def seed(reset: bool = False) -> bool:
    if reset:
        if get_settings().is_production:
            raise SystemExit("Refusing to delete data in production")
        with engine.begin() as connection:
            for table in reversed(Base.metadata.sorted_tables):
                connection.execute(table.delete())
    with SessionLocal() as db:
        if db.scalar(select(func.count()).select_from(User)):
            return False
        rng = np.random.default_rng(23)
        password = hash_password(DEMO_PASSWORD)
        db.add(ClinicSettings(name="Clinique des Jasmins", address="12 avenue des Orangers, Tunis (fictional)",
                              phone="+216 00 000 000", offer_minutes=45, max_overbook_per_day=3))

        def account(email, name, role):
            user = User(email=email, full_name=name, role=role, password_hash=password, is_active=True)
            db.add(user)
            return user

        account("admin@medislot.example", "Nadia Mrad", Role.admin)
        account("reception@medislot.example", "Sofiene Baklouti", Role.reception)
        account("nurse@medislot.example", "Hela Marzouki", Role.nurse)
        specialties = [Specialty(name=n, description=d, icon=i) for n, d, i in SPECIALTIES]
        db.add_all(specialties)
        doctors = []
        for name, s, bio, room, minutes, email in PRACTITIONERS:
            p = Practitioner(full_name=name, specialty=specialties[s], bio=bio, room=room, slot_minutes=minutes, is_active=True,
                             user=account(email, name, Role.doctor) if email else None)
            for weekday in range(6):
                p.rules.append(ScheduleRule(weekday=weekday, start_time=time(8, 30), end_time=time(12, 30)))
                if weekday != 5:
                    p.rules.append(ScheduleRule(weekday=weekday, start_time=time(14), end_time=time(17, 20 if minutes == 40 else 0)))
            db.add(p)
            doctors.append(p)

        people, tendency = [], {}
        me = account("patient@medislot.example", "Lina Haddad", Role.patient)
        me.patient = Patient(full_name=me.full_name, birth_date=date(1993, 4, 17), phone="+216 00 000 101", distance_km=6,
                             reminders_enabled=True)
        people.append(me.patient)
        names = {me.full_name}
        while len(people) < 320:
            name = f"{rng.choice(FIRST)} {rng.choice(LAST)}"
            if name in names:
                continue
            names.add(name)
            age = float(np.clip(rng.gamma(5.2, 8.2), 1, 92))
            n = len(people)
            person = Patient(full_name=name, birth_date=clock.today() - timedelta(days=int(age * 365.25)),
                             phone=f"+216 00 000 {n + 101}", distance_km=float(np.clip(rng.lognormal(1.7, .8), .3, 80)),
                             reminders_enabled=bool(rng.random() < .86))
            if n < 40:  # some people use the app, the others are managed by the front desk
                user = account(f"patient{n}@medislot.example", name, Role.patient)
                user.patient = person
            db.add(person)
            people.append(person)
        db.flush()
        for person in people:
            tendency[person.id] = float(rng.normal(0, .95))
        children = [p for p in people[1:] if _age(p) < 16]
        adults = [p for p in people[1:] if _age(p) >= 16]

        def someone(practitioner):
            group = children if practitioner is doctors[4] else adults
            return group[int(rng.integers(len(group)))]

        # Twelve weeks of past visits.
        predictor, today, visits_of, past = get_predictor(), clock.today(), {}, []
        for offset in range(-84, 0):
            day = today + timedelta(days=offset)
            for p in doctors:
                for start, end in scheduling.grid(p, day):
                    if rng.random() > .5:
                        continue
                    person = someone(p)
                    if any(abs((start - v).total_seconds()) < 5400 for v in visits_of.get(person.id, [])):
                        continue
                    lead = float(np.clip(rng.gamma(1.4, 8.5), .1, 60))
                    booked, first = start - timedelta(days=lead), person.id not in visits_of
                    kind = "first_visit" if first else str(rng.choice(["follow_up", "check_up", "procedure"], p=[.55, .3, .15]))
                    row = Appointment(patient=person, practitioner=p, starts_at=start, ends_at=end, visit_type=kind,
                                      booked_at=booked, source=str(rng.choice(["patient", "staff"])), is_overbook=False,
                                      reschedules=int(rng.choice([0, 1, 2], p=[.84, .13, .03])))
                    chance = true_probability(
                        tendency=tendency[person.id], lead_days=lead, hour=clock.local(start).hour, weekday=day.weekday(),
                        age=(day - person.birth_date).days / 365.25, distance_km=person.distance_km, is_new=first,
                        reschedules=row.reschedules, reminders_enabled=person.reminders_enabled, visit_type=kind)
                    row.status = Status.no_show if rng.random() < chance else Status.completed
                    db.add(row)
                    visits_of.setdefault(person.id, []).append(start)
                    past.append(row)
        db.flush()
        if predictor:  # features only look at what was known at booking time, so the order does not matter
            inputs = [features.build(db, a.patient, a.starts_at, a.booked_at, a.visit_type, a.reschedules) for a in past]
            for a, result in zip(past, predictor.predict_many(inputs)):
                a.risk, a.risk_band = result["risk"], result["band"]
                a.risk_factors, a.model_version = result["factors"], result["version"]
        for start_offset, p in ((-61, doctors[0]), (-20, doctors[2])):
            for back in range(7):
                slots = scheduling.grid(p, today + timedelta(days=start_offset - back))
                taken = {a.starts_at for a in db.scalars(select(Appointment).where(Appointment.practitioner_id == p.id)).unique()}
                free = [s for s in slots if s[0] not in taken]
                if free:
                    db.add(Appointment(patient=me.patient, practitioner=p, starts_at=free[0][0], ends_at=free[0][1],
                                       visit_type="follow_up", status=Status.completed, booked_at=free[0][0] - timedelta(days=9),
                                       source="patient", is_overbook=False, reschedules=0, risk=.11, risk_band="low"))
                    break
        db.flush()

        # Two weeks ahead, busiest first, through the same service the apps use.
        for offset in range(0, 15):
            seen_today = set()
            day = today + timedelta(days=offset)
            fill = max(.92 - offset * .05, .3)
            for p in doctors:
                for start, end in scheduling.grid(p, day):
                    if rng.random() > fill:
                        continue
                    person = next((x for x in (someone(p) for _ in range(12)) if x.id not in seen_today), None)
                    if person is None:
                        continue
                    seen_today.add(person.id)
                    if start <= clock.now():  # this morning's visits already have an outcome
                        if booking._busy(db, person.id, start, end):
                            continue
                        ended = end <= clock.now()
                        row = Appointment(patient=person, practitioner=p, starts_at=start, ends_at=end, visit_type="follow_up",
                                          booked_at=start - timedelta(days=6), source="staff", is_overbook=False, reschedules=0,
                                          status=(Status.completed if rng.random() > .16 else Status.no_show) if ended else Status.arrived)
                        db.add(row)
                        db.flush()
                        booking.score(db, row)
                        continue
                    if booking._busy(db, person.id, start, end):
                        continue
                    row = Appointment(patient=person, practitioner=p, starts_at=start, ends_at=end,
                                      visit_type="follow_up" if person.id in visits_of else "first_visit", source="staff",
                                      booked_at=clock.now() - timedelta(days=float(rng.uniform(1, 25))), is_overbook=False,
                                      reschedules=int(rng.choice([0, 1], p=[.85, .15])), status=Status.booked)
                    db.add(row)
                    db.flush()
                    booking.score(db, row)
                    reminders.plan(db, row)
                    if rng.random() < .3:
                        row.status, row.confirmed_at = Status.confirmed, clock.now()
                        reminders.after_confirmation(db, row)
        db.flush()
        _demo_patient(db, me, doctors)
        _waiting_people(db, people, doctors, rng)
        _questionnaires(db, me, doctors[4])
        db.query(AgentRun).delete()  # the log starts with what happens in the demo itself
        for notice in db.scalars(select(Notification).where(Notification.kind == "triage")):
            notice.read_at = None
        db.commit()
        return True


def _age(person) -> float:
    return (clock.today() - person.birth_date).days / 365.25


def _demo_patient(db, me, doctors) -> None:
    """A visit with the family doctor soon, and a later one the patient would like to bring forward."""
    for p, earliest, kind in ((doctors[0], 1, "check_up"), (doctors[2], 9, "follow_up")):
        for offset in range(earliest, 30):
            free = [s for s in scheduling.day_slots(db, p, clock.today() + timedelta(days=offset)) if s.state == "free"]
            if free:
                row = booking.book(db, patient=me.patient, practitioner=p, starts_at=free[len(free) // 2].starts_at, visit_type=kind,
                                   actor=me, source="patient")
                break
        if p is doctors[2]:
            db.add(WaitlistEntry(patient=me.patient, specialty_id=p.specialty_id, practitioner_id=p.id, appointment_id=row.id,
                                 earliest=clock.today(), latest=clock.local(row.starts_at).date(), day_part="any", auto_book=False,
                                 priority=0, status=EntryStatus.waiting, created_at=clock.now() - timedelta(days=5)))
    reminders.notify(db, me.id, "message", "Welcome to MediSlot", "Your visits, reminders and questionnaires live here.")


def _waiting_people(db, people, doctors, rng) -> None:
    groups = [p for p in people[1:] if _age(p) >= 16], [p for p in people[1:] if _age(p) < 16]
    for n in range(14):
        p = doctors[n % len(doctors)]
        person = groups[p is doctors[4]][n]
        db.add(WaitlistEntry(
            patient=person, specialty_id=p.specialty_id, practitioner_id=p.id if n % 3 == 0 else None, earliest=clock.today(),
            latest=clock.today() + timedelta(days=int(rng.integers(6, 25))), day_part=["any", "morning", "afternoon"][n % 3],
            auto_book=n % 4 == 0, priority=1 if n == 4 else 0, status=EntryStatus.waiting,
            created_at=clock.now() - timedelta(days=float(rng.uniform(.5, 12)))))


SCRIPTS = [
    ("Knee pain when I climb stairs", ["None of these"], "1 to 4 weeks ago", 5, "Getting worse", "Some things are hard",
     "Paracetamol now and then", "Penicillin", "", "Can I keep playing football?"),
    ("Yearly check-up", ["None of these"], None, None, None, None, "", "", "High blood pressure in the family", ""),
    ("Itchy rash on both arms", ["None of these"], "In the last 3 days", 4, "About the same", "Slowly", "", "Latex", "", "Is it contagious?"),
    ("Dizzy spells and palpitations", ["None of these"], "In the last 3 days", 7, "Getting worse", "Often", "Bisoprolol", "", "", ""),
    ("It feels strange since the other day", ["None of these"], "I don't know", 3, "I don't know", None, "", "", "", ""),
    ("Stomach cramps after meals", ["None of these"], "1 to 4 weeks ago", 6, "About the same", "Yes", "", "", "Appendix removed in 2015", ""),
    ("Chest pressure since this morning", None, None, None, None, None, None, None, None, None),
]


def _questionnaires(db, me, child_doctor) -> None:
    rows = db.scalars(select(Appointment).where(
        Appointment.starts_at > clock.now(), Appointment.patient_id != me.patient.id,
        Appointment.practitioner_id != child_doctor.id, Appointment.status.in_((Status.booked, Status.confirmed)))
        .order_by(Appointment.starts_at).limit(60)).unique().all()
    for script, row in zip(SCRIPTS, rows[::3]):
        reason, flags, onset, severity, trend, follow, medicines, allergies, conditions, question = script
        values = dict(consent="Yes, let's start", reason=reason, red_flags=flags, onset=onset, severity=severity, trend=trend,
                      follow_up=follow, medicines=medicines or "", allergies=allergies or "", conditions=conditions or "",
                      question=question or "")
        state = intake.start(db, row)
        while state.status.value == "in_progress":
            key = intake.next_question(state.answers)["key"]
            intake.answer(db, state, key, values[key])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--reset", action="store_true")
    done = seed(parser.parse_args().reset)
    print("The demo clinic is ready." if done else "Data already exists. Use --reset to start again.")
