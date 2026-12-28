"""Pre-consultation summary. Every line repeats something the patient said or a recorded fact, with its source."""
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from .. import clock
from ..models import Appointment, Intake, Status
from . import triage
from .guardrails import safe

NOTICE = "Prepared from the patient's own answers. It contains no diagnosis and may be incomplete."


def build(db: Session, intake: Intake) -> dict:
    answers, appointment = intake.answers, intake.appointment
    patient = appointment.patient
    sections, missing = [], []

    def section(title: str, lines: list[tuple[str, str]]) -> None:
        if lines:
            sections.append({"title": title, "lines": [{"text": t, "source": s} for t, s in lines]})

    def quote(key: str) -> str | None:
        value = (answers.get(key) or "").strip() if isinstance(answers.get(key), str) else ""
        return f"“{value}”" if value else None

    said = "Patient's answer"
    section("Reason for the visit", [(quote("reason"), said)] if quote("reason") else [])

    story = []
    if answers.get("onset"):
        story.append((safe(f"Started: {answers['onset'].lower()}"), said))
    if answers.get("severity") is not None:
        story.append((safe(f"Discomfort today: {answers['severity']} out of 10"), said))
    if answers.get("trend"):
        story.append((safe(f"Change over time: {answers['trend'].lower()}"), said))
    if answers.get("follow_up"):
        prompt = triage.FOLLOW_UPS[answers["topic"]][1]
        story.append((f"{prompt} {answers['follow_up']}", said))
    section("How it is going", story)

    if "red_flags" in answers:
        ticked = [triage.RED_FLAGS[f][0] for f in answers["red_flags"]]
        section("Warning signs", [(t, "Checklist") for t in ticked] or [("None ticked in the checklist", "Checklist")])

    background = []
    for key, label in (("medicines", "Medicines"), ("allergies", "Allergies"), ("conditions", "Health history")):
        if quote(key):
            background.append((f"{label}: {quote(key)}", said))
        else:
            missing.append(label)
    section("Background", background)

    questions = [*(answers.get("raised_questions") or []), *([answers["question"]] if answers.get("question") else [])]
    section("Questions for you", [(f"“{q}”", said) for q in dict.fromkeys(questions)])

    done, missed, last = db.execute(
        select(func.count().filter(Appointment.status == Status.completed),
               func.count().filter(Appointment.status == Status.no_show),
               func.max(Appointment.starts_at).filter(Appointment.status == Status.completed))
        .where(Appointment.patient_id == patient.id)).one()
    history = f"{done} completed, {missed} missed"
    if last:
        history += f", last seen {clock.local(last):%d %B %Y}"
    section("Visits here", [(history, "Appointment records")])
    return {"sections": sections, "missing": missing, "notice": NOTICE, "generated_at": clock.now().isoformat()}
