"""Urgency estimate. A transparent triage aid: it sorts cases for staff, it never names a condition.

The rules only move in one direction. Any sign of danger raises the level, nothing the patient or a
language model says can lower it, and only a member of staff can override the result.
"""
import re
from dataclasses import dataclass, field

from ..models import Urgency

# key: (what the patient sees, sensitive topic)
RED_FLAGS = {
    "chest_pain": ("Chest pain or pressure", False),
    "breathing": ("Trouble breathing while resting", False),
    "stroke_signs": ("Sudden weakness, drooping face or trouble speaking", False),
    "bleeding": ("Heavy bleeding that does not stop", False),
    "fainting": ("Fainting, seizure or sudden confusion", False),
    "allergic": ("Swelling of the face or throat", False),
    "self_harm": ("Thoughts of harming myself", True),
}

_FLAG_WORDS = {
    "chest_pain": r"chest (pain|pressure|tight\w*)|(pain|pressure|tightness) (in|on|across) (my |the )?chest|crushing pain",
    "breathing": r"(can'?t|cannot|can not|hard to|trouble|difficulty|struggl\w+ to|short(ness)? of) breath\w*|suffocat\w+|chok\w+",
    "stroke_signs": r"(face|mouth) (is )?droop\w*|slurred|can'?t (speak|move my (arm|leg))|sudden(ly)? (weak\w*|numb\w*|blind\w*)|"
                    r"(arm|leg|side) (went|is|has gone) numb",
    "bleeding": r"(heavy|severe|non-?stop|uncontroll\w+) bleed\w*|bleed\w* (a lot|heavily|won'?t stop)|"
                r"(cough\w*|vomit\w*|throw\w*|spit\w*)( up)?( some| a lot of| bright red)? blood|blood in my (vomit|stool|urine)",
    "fainting": r"faint(ed|ing)?|pass(ed|ing) out|seizures?|convulsion\w*|unconscious|sudden confusion",
    "allergic": r"(throat|tongue|face|lips) (is |are )?swell\w*|swollen (throat|tongue|face|lips)|anaphyla\w+",
    "self_harm": r"suicid\w*|kill myself|end my life|(hurt|harm)(ing)? myself|self.?harm|(don'?t|do not) want to live|better off dead",
}
_SENSITIVE = re.compile(r"\b(abuse[ds]?|assault\w*|rape[ds]?|violen\w+|(hits|beats|hurts) me|overdose\w*|miscarr\w+|"
                        r"addict\w*|eating disorder)\b", re.I)
# Only a plain denial right before the sign counts ("no chest pain", "never had any fainting"). Anything looser,
# such as "I can not sleep because of chest pain", stays a warning.
_NEGATION = re.compile(r"\b(no|not|never|without|denies|don'?t|do not|haven'?t|have not|didn'?t|did not)\s+"
                       r"((had|have|having|feel|felt|get|got|any|a|an|the|been)\s+){0,3}$", re.I)

TOPICS = {
    "breathing": r"cough\w*|cold|flu|sore throat|sinus\w*|wheez\w*|breath\w*|asthma|congest\w*",
    "stomach": r"stomach|belly|abdom\w*|nause\w*|vomit\w*|diarrh\w*|constipat\w*|heartburn|digest\w*",
    "pain": r"pain\w*|ache\w*|aching|hurts?|sore|sprain\w*|back|knee\w*|shoulder\w*|joint\w*|neck|migraine\w*|headache\w*",
    "skin": r"skin|rash\w*|itch\w*|mole\w*|acne|spots?|eczema|wound\w*|burn\w*",
    "fever": r"fever\w*|temperature|chills|shiver\w*",
    "heart": r"palpitation\w*|heart\w*|blood pressure|dizz\w*",
    "mood": r"anxi\w*|stress\w*|sleep\w*|insomnia|sad\w*|depress\w*|panic\w*|mood",
    "routine": r"check.?up|follow.?up|renew\w*|prescription|results?|vaccin\w*|certificate|screening|routine|control visit",
}

FOLLOW_UPS = {
    "breathing": ("breathing_effort", "Does it get harder to breathe when you walk or climb stairs?",
                  ["No", "A little", "A lot", "Not sure"]),
    "stomach": ("keeps_fluids", "Can you eat and drink as usual?", ["Yes", "Only a little", "No, nothing stays down", "Not sure"]),
    "pain": ("daily_life", "How much does it get in the way of your day?", ["Not much", "Some things are hard", "I can't do my usual day", "Not sure"]),
    "skin": ("spreading", "Is the area growing or changing?", ["No", "Slowly", "Quickly", "Not sure"]),
    "fever": ("temperature", "What is the highest temperature you measured?", ["Below 38 °C", "38 to 39 °C", "Above 39 °C", "Not measured"]),
    "heart": ("at_rest", "Does it happen while you are resting?", ["No", "Sometimes", "Often", "Not sure"]),
    "mood": ("coping", "How are you managing day to day?", ["I'm managing", "It's difficult", "I can't manage", "Not sure"]),
}
_WORRYING = {"A lot", "No, nothing stays down", "I can't do my usual day", "Quickly", "Above 39 °C", "Often", "I can't manage"}
_UNSURE = {"Not sure", "Not measured"}


def flags_in(text: str) -> set[str]:
    found = set()
    for key, pattern in _FLAG_WORDS.items():
        for match in re.finditer(rf"\b({pattern})", text, re.I):
            clause = re.split(r"[.,;!?]|\bbut\b", text[:match.start()], flags=re.I)[-1]
            if not _NEGATION.search(clause):
                found.add(key)
    return found


def topic_of(text: str) -> str | None:
    return next((t for t, pattern in TOPICS.items() if re.search(rf"\b({pattern})\b", text, re.I)), None)


def is_sensitive(text: str) -> bool:
    return bool(_SENSITIVE.search(text))


@dataclass
class Assessment:
    urgency: Urgency = Urgency.routine
    confidence: float = 0.9
    reasons: list[str] = field(default_factory=list)
    needs_human: bool = False

    def raise_to(self, level: Urgency, reason: str) -> None:
        if level.rank > self.urgency.rank:
            self.urgency = level
        self.reasons.append(reason)


def assess(answers: dict, age: float) -> Assessment:
    result = Assessment()
    texts = [str(answers.get(k) or "") for k in ("reason", "conditions", "question")]
    mentioned = set().union(*(flags_in(t) for t in texts)) | set(answers.get("model_flags") or [])
    ticked = {f for f in answers.get("red_flags") or [] if f in RED_FLAGS}

    for flag in sorted(mentioned | ticked):
        result.raise_to(Urgency.emergency, f"Reported: {RED_FLAGS[flag][0].lower()}")
    if any(is_sensitive(t) for t in texts) or answers.get("model_sensitive"):
        result.raise_to(Urgency.urgent, "Sensitive topic: needs a person")
        result.needs_human = True

    severity, trend, onset = answers.get("severity"), answers.get("trend"), answers.get("onset")
    recent = onset in ("Today", "In the last 3 days")
    if severity is not None and severity >= 8:
        result.raise_to(Urgency.urgent, f"Discomfort rated {severity} out of 10")
    elif severity is not None and severity >= 5:
        result.raise_to(Urgency.soon, f"Discomfort rated {severity} out of 10")
    if trend == "Getting worse":
        result.raise_to(Urgency.urgent if recent and (severity or 0) >= 6 else Urgency.soon, "Getting worse")

    follow_up = answers.get("follow_up")
    if follow_up in _WORRYING:
        result.raise_to(Urgency.urgent if answers.get("topic") in ("breathing", "stomach", "heart", "mood") else Urgency.soon,
                        f"Answered “{follow_up}” to a follow-up question")
    if answers.get("topic") == "fever" and age < 1:
        result.raise_to(Urgency.urgent, "Fever in a baby")
    if age >= 75 and result.urgency == Urgency.soon:
        result.raise_to(Urgency.urgent, "Aged 75 or over with symptoms that need attention")

    if "reason" in answers and answers.get("topic") is None and result.urgency != Urgency.emergency:
        result.confidence -= 0.4
        result.reasons.append("The reason for the visit was not understood")
    unsure = sum(answers.get(k) in _UNSURE | {"I don't know"} for k in ("follow_up", "onset", "trend"))
    result.confidence -= 0.15 * unsure
    if unsure:
        result.reasons.append(f"{unsure} answers were “not sure”")
    if mentioned and "red_flags" in answers and not ticked:
        result.confidence -= 0.35
        result.reasons.append("The written answer and the checklist do not match")
    if severity is not None and severity >= 7 and trend == "Getting better":
        result.confidence -= 0.2
        result.reasons.append("High discomfort but getting better")
    if answers.get("model_unclear"):
        result.confidence -= 0.2
        result.reasons.append("Parts of the written answer were unclear")

    result.confidence = round(max(result.confidence, 0.05), 2)
    if result.urgency.rank >= Urgency.urgent.rank or result.confidence < 0.6:
        result.needs_human = True
    if not result.reasons:
        result.reasons.append("No warning sign was reported")
    return result
