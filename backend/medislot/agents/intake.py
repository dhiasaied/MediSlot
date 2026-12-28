"""Pre-visit conversation. Asks one question at a time and adapts to the answers."""
from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.orm import Session

from .. import clock
from ..config import get_settings
from ..models import AgentRun, Appointment, Intake, IntakeStatus, Role, Urgency, User
from . import guardrails, llm, reminders, summary, triage

NONE = "None of these"
ONSETS = ["Today", "In the last 3 days", "1 to 4 weeks ago", "More than a month ago", "I don't know"]
TRENDS = ["Getting better", "About the same", "Getting worse", "I don't know"]


def _text(key, prompt, hint="", optional=False):
    return dict(key=key, kind="text", prompt=prompt, hint=hint, optional=optional, options=[])


def _choice(key, prompt, options):
    return dict(key=key, kind="choice", prompt=prompt, hint="", optional=False, options=options)


def next_question(answers: dict) -> dict | None:
    """The first question that still matters given what is already known."""
    topic = answers.get("topic")
    if "consent" not in answers:
        return _choice("consent", "May I ask a few questions to help your care team prepare? Only the clinical team can read your answers.",
                       ["Yes, let's start", "No, thank you"])
    if "reason" not in answers:
        return _text("reason", "What would you like help with at this visit? Use your own words.", "For example: knee pain since Sunday")
    if "red_flags" not in answers:
        return dict(key="red_flags", kind="multi", prompt="Do you have any of these right now?", hint="", optional=False,
                    options=[label for label, _ in triage.RED_FLAGS.values()] + [NONE])
    if topic != "routine":
        if "onset" not in answers:
            return _choice("onset", "When did it start?", ONSETS)
        if "severity" not in answers:
            return dict(key="severity", kind="scale", prompt="How strong is the discomfort today?",
                        hint="0 is none, 10 is the worst you can imagine", optional=False, options=[])
        if "trend" not in answers:
            return _choice("trend", "How has it changed since it started?", TRENDS)
        if topic in triage.FOLLOW_UPS and "follow_up" not in answers:
            _, prompt, options = triage.FOLLOW_UPS[topic]
            return _choice("follow_up", prompt, options)
    for key, prompt, hint in (
            ("medicines", "Which medicines do you take, if any?", "Names are enough"),
            ("allergies", "Do you have any allergies?", "Medicines, food, latex"),
            ("conditions", "Is there anything in your health history the team should know?", "Past operations, long-term conditions"),
            ("question", "What is the one thing you want to ask at this visit?", "")):
        if key not in answers:
            return _text(key, prompt, hint, optional=True)
    return None


def _say(intake: Intake, sender: str, text: str) -> None:
    if sender == "assistant":
        guardrails.safe(text)
    # A new list, so SQLAlchemy notices the change to the encrypted document.
    intake.messages = [*intake.messages, {"from": sender, "text": text, "at": clock.now().isoformat()}]


def start(db: Session, appointment: Appointment) -> Intake:
    if appointment.intake:
        return appointment.intake
    intake = Intake(appointment=appointment, messages=[], answers={}, status=IntakeStatus.in_progress, needs_human=False)
    _say(intake, "assistant", "Hello. I'm the MediSlot assistant, an automated helper. I collect information for your "
                              "care team; I don't give medical advice.")
    _say(intake, "assistant", next_question({})["prompt"])
    db.add(intake)
    db.flush()
    return intake


def _validate(question: dict, value):
    kind = question["kind"]
    bad = HTTPException(422, "This answer does not match the question")
    if kind == "scale":
        if isinstance(value, bool) or not isinstance(value, int) or not 0 <= value <= 10:
            raise bad
    elif kind == "multi":
        if not isinstance(value, list) or not value or any(v not in question["options"] for v in value):
            raise bad
        if NONE in value and len(value) > 1:
            raise bad
    elif not isinstance(value, str) or (kind == "choice" and value not in question["options"]):
        raise bad
    elif kind == "text":
        value = value.strip()[:1000]
        if not value and not question["optional"]:
            raise bad
    return value


def answer(db: Session, intake: Intake, key: str, value) -> Intake:
    if intake.status != IntakeStatus.in_progress:
        raise HTTPException(409, "This questionnaire is closed")
    question = next_question(intake.answers)
    if question is None or question["key"] != key:
        raise HTTPException(409, "This question was already answered")
    value = _validate(question, value)
    answers = dict(intake.answers)
    shown = ", ".join(value) if isinstance(value, list) else str(value) or "Nothing to add"
    _say(intake, "patient", shown)

    if key == "red_flags":
        labels = {label: flag for flag, (label, _) in triage.RED_FLAGS.items()}
        value = [labels[v] for v in value if v in labels]
    answers[key] = value

    if key == "consent" and value != "Yes, let's start":
        intake.answers, intake.status, intake.finished_at = answers, IntakeStatus.completed, clock.now()
        _say(intake, "assistant", "That's fine. Your appointment does not change, and the team will ask what they need on the day.")
        return intake

    if question["kind"] == "text" and value:
        reading = llm.read(value) if key in ("reason", "conditions", "question") else None
        if key == "reason":
            answers["topic"] = triage.topic_of(value)
        if reading:
            if key == "reason" and answers["topic"] is None and reading.topic != "unknown":
                answers["topic"] = reading.topic
            answers["model_flags"] = sorted({*answers.get("model_flags", []), *reading.flags})
            answers["model_sensitive"] = answers.get("model_sensitive", False) or reading.sensitive
            answers["model_unclear"] = answers.get("model_unclear", False) or (key == "reason" and reading.unclear)
        if guardrails.asks_for_diagnosis(value):
            _say(intake, "assistant", guardrails.NO_DIAGNOSIS)
            if key != "question":
                answers["raised_questions"] = [*answers.get("raised_questions", []), value]
    intake.answers = answers

    age = (clock.today() - intake.appointment.patient.birth_date).days / 365.25
    assessment = triage.assess(answers, age)
    if assessment.urgency == Urgency.emergency:
        return _escalate(db, intake, assessment)

    upcoming = next_question(answers)
    if upcoming:
        _say(intake, "assistant", upcoming["prompt"])
        return intake
    return _finish(db, intake, assessment)


def _store(intake: Intake, assessment: triage.Assessment) -> None:
    intake.urgency, intake.confidence = assessment.urgency, assessment.confidence
    intake.reasons, intake.needs_human = assessment.reasons, assessment.needs_human
    intake.finished_at = clock.now()


def _escalate(db: Session, intake: Intake, assessment: triage.Assessment) -> Intake:
    number = get_settings().emergency_number
    flags = {*triage.flags_in(" ".join(str(intake.answers.get(k) or "") for k in ("reason", "conditions", "question"))),
             *(intake.answers.get("red_flags") or []), *(intake.answers.get("model_flags") or [])}
    if "self_harm" in flags:
        _say(intake, "assistant", f"Thank you for telling me. You deserve support from a person right now. If you are in danger, "
                                  f"call {number} or go to the nearest emergency department, and stay with someone you trust.")
    else:
        _say(intake, "assistant", f"What you describe should not wait for an appointment. Call {number} now or go to the "
                                  "nearest emergency department. Do not drive yourself.")
    _say(intake, "assistant", "I'm stopping the questions here and alerting the care team. Please don't wait for their call before getting help.")
    _store(intake, assessment)
    intake.status = IntakeStatus.escalated
    _alert(db, intake, "Emergency signs reported")
    intake.summary = summary.build(db, intake)
    return intake


def _finish(db: Session, intake: Intake, assessment: triage.Assessment) -> Intake:
    _store(intake, assessment)
    if assessment.needs_human:
        intake.status = IntakeStatus.escalated
        _say(intake, "assistant", "Thank you. A member of the care team will read your answers before the visit and may call you. "
                                  f"If you feel worse, don't wait: call {get_settings().emergency_number}.")
        _alert(db, intake, "Answers need a review")
    else:
        intake.status = IntakeStatus.completed
        _say(intake, "assistant", "Thank you, that's everything. Your doctor will have your answers before the visit. "
                                  f"If you feel worse, don't wait: call {get_settings().emergency_number}.")
    intake.summary = summary.build(db, intake)
    return intake


def _alert(db: Session, intake: Intake, title: str) -> None:
    nurses = db.scalars(select(User).where(User.role == Role.nurse, User.is_active)).all()
    for nurse in nurses:
        reminders.notify(db, nurse.id, "triage", title, f"Visit #{intake.appointment_id} is waiting in the triage queue.",
                         intake.appointment_id)
    db.add(AgentRun(agent="triage", trigger=f"Questionnaire of visit #{intake.appointment_id}",
                    outcome="Escalated to a person",
                    steps=[{"step": "observe", "text": "The answers were assessed with the triage rules"},
                           {"step": "decide", "text": "The case is urgent, sensitive or uncertain"},
                           {"step": "act", "text": f"Alerted {len(nurses)} nurses and stopped automated handling"}]))
