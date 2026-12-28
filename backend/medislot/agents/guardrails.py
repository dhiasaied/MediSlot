"""Hard limits on what the assistant may say. Applied to every sentence MediSlot writes itself."""
import re

_DIAGNOSIS = re.compile(
    r"\b(you (probably |likely |may |might |could )?(have|suffer from) (a |an |the )?(?!an appointment|appointment|question|"
    r"questions|answered|any|been|something|new|more|shared)\w+|(this|it) (is|looks like|sounds like|could be|may be|might be) "
    r"(a |an )?(sign of|symptom of|case of)|consistent with|suggestive of|diagnos(is|ed) (is|with|of)|"
    r"you should (take|stop taking|start)|no need to see)\b", re.I)

_ASKS_FOR_DIAGNOSIS = re.compile(
    r"\b(what (do|could|might) i have|do i have|could (it|this) be|is (it|this) (serious|cancer|dangerous|normal|an? )|"
    r"what('s| is) wrong with me|diagnos|what should i take|can i (take|stop)|which (medicine|drug|pill))", re.I)

NO_DIAGNOSIS = ("I can't say what is causing this or advise a treatment: that is for your doctor. "
                "I'll pass your question on so you can talk about it together.")


class UnsafeText(ValueError):
    """Raised when generated text reads like a diagnosis or a treatment."""


def safe(text: str) -> str:
    if _DIAGNOSIS.search(text):
        raise UnsafeText(text)
    return text


def asks_for_diagnosis(text: str) -> bool:
    return bool(_ASKS_FOR_DIAGNOSIS.search(text))
