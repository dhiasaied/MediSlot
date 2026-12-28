"""Clinic time helpers. Instants are stored in UTC and shown in the clinic's time zone."""
from datetime import UTC, date, datetime, time, timedelta
from zoneinfo import ZoneInfo

from .config import get_settings


def zone() -> ZoneInfo:
    return ZoneInfo(get_settings().timezone)


def now() -> datetime:
    return datetime.now(UTC)


def local(value: datetime) -> datetime:
    return value.astimezone(zone())


def today() -> date:
    return local(now()).date()


def at(day: date, moment: time) -> datetime:
    return datetime.combine(day, moment, tzinfo=zone())


def day_bounds(day: date) -> tuple[datetime, datetime]:
    return at(day, time.min), at(day + timedelta(days=1), time.min)
