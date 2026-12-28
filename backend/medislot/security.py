"""Passwords, tokens, rate limiting and role checks."""
import hashlib
import secrets
import time
from collections import defaultdict, deque
from datetime import UTC, datetime, timedelta

import jwt
from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerifyMismatchError
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import select
from sqlalchemy.orm import Session

from . import clock
from .config import get_settings
from .db import get_db
from .models import RefreshToken, Role, User

_hasher = PasswordHasher()
_bearer = HTTPBearer(auto_error=False)
_DUMMY_HASH = _hasher.hash("no-such-account")


def hash_password(password: str) -> str:
    return _hasher.hash(password)


def verify_password(hashed: str | None, password: str) -> bool:
    """Runs the same work for unknown accounts, so timing does not reveal which emails exist."""
    try:
        _hasher.verify(hashed or _DUMMY_HASH, password)
        return hashed is not None
    except (VerifyMismatchError, InvalidHashError):
        return False


def access_token(user: User) -> str:
    settings = get_settings()
    now = datetime.now(UTC)
    return jwt.encode({"sub": str(user.id), "role": user.role.value, "iat": now, "type": "access",
                       "exp": now + timedelta(minutes=settings.access_token_minutes)},
                      settings.secret_key, algorithm="HS256")


def _digest(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def issue_refresh(db: Session, user: User) -> str:
    token = secrets.token_urlsafe(48)
    db.add(RefreshToken(user_id=user.id, token_hash=_digest(token),
                        expires_at=clock.now() + timedelta(days=get_settings().refresh_token_days)))
    return token


def use_refresh(db: Session, token: str) -> User:
    """Single use: a replayed token revokes every session of that user."""
    row = db.scalar(select(RefreshToken).where(RefreshToken.token_hash == _digest(token)).with_for_update())
    refused = HTTPException(status.HTTP_401_UNAUTHORIZED, "Please sign in again")
    if row is None or row.expires_at < clock.now():
        raise refused
    if row.revoked_at is not None:
        revoke_all(db, row.user_id)
        db.commit()
        raise refused
    user = db.get(User, row.user_id)
    if user is None or not user.is_active:
        raise refused
    row.revoked_at = clock.now()
    return user


def revoke_all(db: Session, user_id: int) -> None:
    db.query(RefreshToken).filter_by(user_id=user_id, revoked_at=None).update({"revoked_at": clock.now()})


class RateLimiter:
    """Sliding window kept in memory; use a shared store when running several API processes."""

    def __init__(self, limit: int, seconds: int):
        self.limit, self.seconds = limit, seconds
        self.hits: dict[str, deque] = defaultdict(deque)

    def check(self, key: str) -> None:
        now = time.monotonic()
        window = self.hits[key]
        while window and now - window[0] > self.seconds:
            window.popleft()
        if len(window) >= self.limit:
            raise HTTPException(status.HTTP_429_TOO_MANY_REQUESTS, "Too many attempts. Wait a minute and try again.")
        window.append(now)


login_limiter = RateLimiter(limit=8, seconds=60)


def current_user(credentials: HTTPAuthorizationCredentials | None = Depends(_bearer),
                 db: Session = Depends(get_db)) -> User:
    refused = HTTPException(status.HTTP_401_UNAUTHORIZED, "Please sign in")
    if credentials is None:
        raise refused
    try:
        claims = jwt.decode(credentials.credentials, get_settings().secret_key, algorithms=["HS256"])
        user = db.get(User, int(claims["sub"])) if claims.get("type") == "access" else None
    except (jwt.PyJWTError, KeyError, ValueError):
        raise refused from None
    if user is None or not user.is_active:
        raise refused
    return user


def allow(*roles: Role):
    def guard(user: User = Depends(current_user)) -> User:
        if user.role not in roles:
            raise HTTPException(status.HTTP_403_FORBIDDEN, "Your role cannot do this")
        return user
    return guard


R = Role
STAFF = (R.reception, R.nurse, R.doctor, R.admin)
DESK = (R.reception, R.nurse, R.admin)     # manages bookings and the waiting list
CLINICAL = (R.nurse, R.doctor)             # may read questionnaire answers and summaries
