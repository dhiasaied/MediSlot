from sqlalchemy.orm import Session

from ..models import AuditLog, User


def record(db: Session, user: User | None, action: str, entity: str, entity_id: int | None = None, **detail) -> None:
    """Adds to the caller's transaction. Never put clinical text in the detail."""
    db.add(AuditLog(user_id=user.id if user else None, action=action, entity=entity, entity_id=entity_id,
                    detail=detail or None))
