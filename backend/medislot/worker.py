"""Background loop: sends due reminders and closes unanswered offers."""
import logging
import threading

from sqlalchemy import text

from .agents import reminders, waitlist
from .config import get_settings
from .db import SessionLocal

log = logging.getLogger("medislot.worker")
LOCK_KEY = 5405_2026  # advisory lock, so only one API process does the round


def tick() -> dict:
    with SessionLocal() as db:
        if not db.scalar(text("select pg_try_advisory_xact_lock(:key)"), {"key": LOCK_KEY}):
            return {"skipped": True}
        result = {"reminders": reminders.dispatch_due(db), "expired_offers": waitlist.sweep(db)}
        db.commit()
        return result


class Worker(threading.Thread):
    def __init__(self):
        super().__init__(name="medislot-worker", daemon=True)
        self.stopping = threading.Event()

    def run(self):
        while not self.stopping.wait(get_settings().worker_interval_seconds):
            try:
                tick()
            except Exception:  # the loop must survive a failed round
                log.exception("Background round failed")
