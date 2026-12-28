"""Firebase Cloud Messaging delivery. Without credentials the message stays in the in-app inbox only."""
import logging
from functools import lru_cache

from sqlalchemy import select
from sqlalchemy.orm import Session

from ..config import get_settings
from ..models import Device, Notification

log = logging.getLogger("medislot.push")


@lru_cache
def _app():
    path = get_settings().firebase_credentials
    if not path:
        return None
    import firebase_admin
    from firebase_admin import credentials
    return firebase_admin.initialize_app(credentials.Certificate(path))


def deliver(db: Session, notice: Notification) -> str:
    devices = db.scalars(select(Device).where(Device.user_id == notice.user_id)).all()
    if _app() is None:
        return "in-app only: push is not configured"
    if not devices:
        return "in-app only: no registered device"
    from firebase_admin import messaging
    sent = 0
    for device in devices:
        # The lock screen can be read by anyone, so the push says nothing about the visit itself.
        message = messaging.Message(
            token=device.token,
            notification=messaging.Notification(title="MediSlot", body=lock_screen_text(notice)),
            data={"kind": notice.kind, "notification_id": str(notice.id),
                  "appointment_id": str(notice.appointment_id or "")})
        try:
            messaging.send(message)
            sent += 1
        except messaging.UnregisteredError:
            db.delete(device)
        except Exception:  # one unreachable device must not stop the others
            log.exception("Push delivery failed for device %s", device.id)
    return f"pushed to {sent} of {len(devices)} devices"


def lock_screen_text(notice: Notification) -> str:
    return {"offer": "An earlier time is available. Open the app to answer.",
            "reminder": "You have an upcoming appointment. Open the app to see it.",
            }.get(notice.kind, "You have a new message from your clinic.")
