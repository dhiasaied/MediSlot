"""Waiting-list agent, triage rules, questionnaire and the limits on what the assistant may say."""
from datetime import timedelta
from types import SimpleNamespace

import pytest
from conftest import CALM, at
from sqlalchemy import select

from medislot.agents import guardrails, intake, llm, triage
from medislot.config import get_settings
from medislot.models import AgentRun, Intake, Urgency, WaitlistEntry
from medislot.worker import tick

# ---------------------------------------------------------------- waiting list

def open_offer(clinic, who):
    return next(iter(clinic.call(who, "GET", "/offers")), None)


def freed(clinic, start=None):
    """Lina gives up a slot, which wakes the agent."""
    visit = clinic.book("lina", start or at(11, day=3))["id"]
    clinic.call("lina", "POST", f"/appointments/{visit}/cancel")


def test_a_cancelled_slot_is_offered_and_held(clinic):
    clinic.wait("omar")
    freed(clinic)
    offer = open_offer(clinic, "omar")
    assert offer["starts_at"][11:16] == "11:00"
    clinic.book("sara", at(11, day=3), status=409)
    visit = clinic.call("omar", "POST", f"/offers/{offer['id']}/accept")
    assert visit["status"] == "booked" and clinic.call("omar", "GET", "/waitlist") == []
    clinic.call("omar", "POST", f"/offers/{offer['id']}/accept", status=409)


def test_a_refusal_goes_to_the_next_person_and_never_comes_back(clinic):
    clinic.wait("omar")
    clinic.wait("sara")
    clinic.call("nurse", "POST", f"/waitlist/{clinic.call('sara', 'GET', '/waitlist')[0]['id']}/priority", {"priority": 2})
    freed(clinic)
    assert open_offer(clinic, "omar") is None
    clinic.call("sara", "POST", f"/offers/{open_offer(clinic, 'sara')['id']}/decline", status=204)
    clinic.call("omar", "POST", f"/offers/{open_offer(clinic, 'omar')['id']}/decline", status=204)
    assert open_offer(clinic, "sara") is None and open_offer(clinic, "omar") is None


def test_silence_passes_the_slot_on(clinic, now):
    clinic.wait("omar")
    now.set(at(7, 1))
    clinic.wait("sara")
    freed(clinic)
    offer = open_offer(clinic, "omar")
    now.set(at(7, 47))
    assert tick()["expired_offers"] == 1
    clinic.call("omar", "POST", f"/offers/{offer['id']}/accept", status=409)
    assert open_offer(clinic, "sara")


def test_an_offer_belongs_to_one_person(clinic):
    clinic.wait("omar")
    freed(clinic)
    clinic.call("sara", "POST", f"/offers/{open_offer(clinic, 'omar')['id']}/accept", status=404)


@pytest.mark.parametrize("wish", [{"day_part": "afternoon"}, {"latest": at(9, day=1).date().isoformat()}])
def test_wishes_are_respected(clinic, wish):
    clinic.wait("omar", **wish)
    freed(clinic)
    assert open_offer(clinic, "omar") is None


def test_automatic_booking_moves_the_later_visit_and_passes_its_slot_on(clinic):
    later = clinic.book("omar", at(15, day=10))["id"]
    clinic.wait("omar", auto_book=True, appointment_id=later, latest=at(9, day=9).date().isoformat())
    clinic.wait("sara", earliest=at(9, day=10).date().isoformat())
    freed(clinic)
    visits = {v["id"]: v for v in clinic.call("omar", "GET", "/appointments")}
    assert visits.pop(later)["status"] == "cancelled"
    assert next(iter(visits.values()))["starts_at"][11:16] == "11:00"
    assert open_offer(clinic, "sara")["starts_at"][11:16] == "15:00"


def test_a_slot_within_a_day_is_asked_about_first_even_with_automatic_booking(clinic):
    clinic.wait("omar", auto_book=True)
    freed(clinic, at(15))
    assert open_offer(clinic, "omar") and clinic.call("omar", "GET", "/appointments") == []


def test_only_nurses_and_administrators_set_priority(clinic):
    entry = clinic.wait("omar")["id"]
    for who, status in (("omar", 403), ("reception", 403), ("nurse", 200), ("admin", 200)):
        clinic.call(who, "POST", f"/waitlist/{entry}/priority", {"priority": 1}, status=status)


def test_leaving_the_list_passes_the_offer_on(clinic):
    clinic.wait("omar")
    clinic.wait("sara")
    freed(clinic)
    clinic.call("omar", "DELETE", f"/waitlist/{clinic.call('omar', 'GET', '/waitlist')[0]['id']}", status=204)
    assert open_offer(clinic, "sara")


def test_the_agent_explains_itself_and_ignores_the_no_show_estimate(clinic, db):
    clinic.wait("omar")
    freed(clinic)
    run = db.scalar(select(AgentRun).where(AgentRun.agent == "waitlist"))
    assert [s["step"] for s in run.steps] == ["observe", "decide", "act"]
    assert "risk" not in str(run.steps).lower() and "no-show" not in str(run.steps).lower()


def test_old_requests_are_closed(clinic, db, now):
    clinic.wait("omar", latest=at(9, day=1).date().isoformat())
    now.set(at(9) + timedelta(days=3))
    tick()
    assert db.scalar(select(WaitlistEntry)).status.value == "withdrawn"


# ---------------------------------------------------------------- triage rules

@pytest.mark.parametrize("text,flag", [
    ("I have chest pain since this morning", "chest_pain"), ("There is a pressure in my chest", "chest_pain"),
    ("I can't breathe well at night", "breathing"), ("My face is drooping", "stroke_signs"),
    ("I fainted twice", "fainting"), ("My throat is swelling", "allergic"), ("I want to end my life", "self_harm"),
    ("No fever but I passed out", "fainting"), ("It won't go away, and I cough up blood", "bleeding"),
    ("I can not sleep because of chest pain", "chest_pain"), ("Not better, still chest pain", "chest_pain"),
    ("No relief from the chest pain", "chest_pain"), ("I vomited blood", "bleeding"),
])
def test_danger_signs_are_found(text, flag):
    assert flag in triage.flags_in(text)


@pytest.mark.parametrize("text", ["I have no chest pain", "Never had a seizure", "Knee pain without any fainting", "A routine check-up",
                                  "I don't have any chest pain", "I have not had a seizure"])
def test_denied_signs_are_not_flags(text):
    assert triage.flags_in(text) == set()


def level(**answers):
    return triage.assess({"reason": "knee pain", "topic": "pain", **answers}, 40)


def test_levels_rise_with_the_answers():
    assert level(severity=2).urgency == Urgency.routine
    assert level(severity=6).urgency == Urgency.soon
    assert level(severity=9).urgency == Urgency.urgent
    assert level(red_flags=["chest_pain"]).urgency == Urgency.emergency


def test_a_calm_answer_never_cancels_a_danger_sign():
    result = level(reason="crushing pain in my chest", red_flags=[], severity=1, trend="Getting better")
    assert result.urgency == Urgency.emergency and result.needs_human


def test_uncertain_and_sensitive_cases_go_to_a_person():
    assert triage.assess({"reason": "it is complicated", "topic": None}, 40).needs_human
    assert level(reason="My partner hits me").needs_human
    assert level(onset="I don't know", trend="I don't know", follow_up="Not sure").needs_human


# ---------------------------------------------------------------- questionnaire

def test_a_calm_questionnaire_ends_with_a_sourced_summary(clinic):
    visit = clinic.book("lina", at(9, day=2))["id"]
    assert clinic.answer("lina", visit, CALM)["status"] == "completed"
    read = clinic.call("doctor", "GET", f"/appointments/{visit}/intake")
    assert read["estimate"] == "routine" and not read["needs_human"]
    titles = [s["title"] for s in read["summary"]["sections"]]
    assert titles[0] == "Reason for the visit" and "Questions for you" in titles
    assert all(line["source"] for s in read["summary"]["sections"] for line in s["lines"])
    assert "Medicines" in read["summary"]["missing"] and "no diagnosis" in read["summary"]["notice"]


def test_an_emergency_stops_the_questions_and_alerts_the_nurses(clinic):
    visit = clinic.book("lina", at(9, day=2))["id"]
    state = clinic.answer("lina", visit, {**CALM, "reason": "Strong chest pain"})
    assert state["status"] == "escalated" and state["question"] is None
    assert "190" in str(state["messages"][-3:])
    assert clinic.call("nurse", "GET", "/notifications")[0]["kind"] == "triage"
    assert clinic.call("nurse", "GET", "/triage")[0]["intake"]["needs_human"]
    clinic.call("lina", "POST", f"/appointments/{visit}/intake/answer", {"key": "red_flags", "value": ["None of these"]}, status=409)


def test_the_alert_itself_carries_no_clinical_detail(clinic):
    visit = clinic.book("lina", at(9, day=2))["id"]
    clinic.answer("lina", visit, {**CALM, "reason": "Strong chest pain"})
    assert "chest" not in str(clinic.call("nurse", "GET", "/notifications"))


def test_saying_no_is_fine(clinic):
    visit = clinic.book("lina", at(9, day=2))["id"]
    state = clinic.answer("lina", visit, {"consent": "No, thank you"})
    assert state["status"] == "completed" and clinic.call("nurse", "GET", "/triage") == []


def test_answers_must_match_the_question(clinic):
    visit = clinic.book("lina", at(9, day=2))["id"]
    clinic.answer("lina", visit, {})
    path = f"/appointments/{visit}/intake/answer"
    clinic.call("lina", "POST", path, {"key": "consent", "value": "Maybe"}, status=422)
    clinic.call("lina", "POST", path, {"key": "severity", "value": 3}, status=409)


def test_staff_can_override_and_must_explain_a_lower_level(clinic):
    visit = clinic.book("lina", at(9, day=2))["id"]
    clinic.answer("lina", visit, {**CALM, "severity": 9})
    path = f"/appointments/{visit}/intake/review"
    clinic.call("reception", "POST", path, {"urgency": "soon", "note": "x"}, status=403)
    clinic.call("nurse", "POST", path, {"urgency": "soon"}, status=422)
    read = clinic.call("nurse", "POST", path, {"urgency": "soon", "note": "Called, pain is under control"})
    assert (read["estimate"], read["final_urgency"], read["reviewer"], read["needs_human"]) == ("urgent", "soon", "Nurse", False)
    assert clinic.call("reception", "GET", f"/appointments/{visit}")["intake"]["overridden"]


# ---------------------------------------------------------------- what the assistant may say

@pytest.mark.parametrize("text", ["You probably have a migraine", "This looks like a sign of infection", "You should take ibuprofen",
                                  "Consistent with arthritis"])
def test_diagnoses_and_treatments_are_blocked(text):
    with pytest.raises(guardrails.UnsafeText):
        guardrails.safe(text)


def test_every_question_passes_the_guardrail():
    for topic in triage.TOPICS:
        answers = {"topic": topic}
        while question := intake.next_question(answers):
            guardrails.safe(question["prompt"])
            answers[question["key"]] = 0
    guardrails.safe(guardrails.NO_DIAGNOSIS)


def test_a_request_for_a_diagnosis_is_declined_and_passed_to_the_doctor(clinic):
    visit = clinic.book("lina", at(9, day=2))["id"]
    clinic.answer("lina", visit, {**CALM, "reason": "Knee pain, what do I have?"})
    read = clinic.call("doctor", "GET", f"/appointments/{visit}/intake")
    assert any("I can't say what is causing this" in m["text"] for m in read["messages"])
    assert "what do I have" in str(next(s for s in read["summary"]["sections"] if s["title"] == "Questions for you"))


# ---------------------------------------------------------------- optional language model

@pytest.fixture
def model(monkeypatch):
    calls = []

    def turn_on(reading=None, error=None, stop_reason="end_turn"):
        def parse(**request):
            calls.append(request)
            if error:
                raise error
            return SimpleNamespace(stop_reason=stop_reason, parsed_output=reading)
        monkeypatch.setattr(get_settings(), "llm_provider", "anthropic")
        monkeypatch.setattr(llm, "_client", lambda: SimpleNamespace(beta=SimpleNamespace(messages=SimpleNamespace(parse=parse))))
        return calls
    return turn_on


def reading(**changes):
    return llm.Reading(**{"topic": "pain", "flags": [], "sensitive": False, "unclear": False, **changes})


def test_the_model_can_raise_a_level(clinic, db, model):
    calls = model(reading(flags=["chest_pain"]))
    visit = clinic.book("lina", at(9, day=2))["id"]
    assert clinic.answer("lina", visit, {**CALM, "reason": "An elephant sits on me"})["status"] == "escalated"
    assert "Lina" not in str(calls) and "medislot.example" not in str(calls)


def test_the_model_cannot_lower_a_level(clinic, db, model):
    model(reading(topic="routine"))
    visit = clinic.book("lina", at(9, day=2))["id"]
    clinic.answer("lina", visit, {**CALM, "reason": "Strong chest pain"})
    assert db.scalar(select(Intake)).urgency == Urgency.emergency


@pytest.mark.parametrize("failure", [dict(error=ValueError("bad reply")), dict(reading=None, stop_reason="refusal"),
                                     dict(reading=None, stop_reason="schema_enforcement_failed")])
def test_the_rules_carry_on_when_the_model_fails(clinic, model, failure):
    model(**failure)
    visit = clinic.book("lina", at(9, day=2))["id"]
    assert clinic.answer("lina", visit, CALM)["status"] == "completed"
