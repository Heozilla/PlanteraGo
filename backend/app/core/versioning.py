"""Optimistic concurrency: every editable row carries `version`; a stale write gets 409."""

from collections.abc import Callable
from typing import Any, Protocol

from fastapi.encoders import jsonable_encoder

from app.core.errors import AppError


class Versioned(Protocol):
    version: int


def bump_version(obj: Versioned, expected: int, current: Callable[[], Any]) -> None:
    """Raise 409 `version_conflict` (with the current object) unless `expected` matches."""
    if obj.version != expected:
        raise AppError(
            "version_conflict",
            "Dữ liệu vừa được người khác thay đổi, vui lòng xem lại bản mới nhất",
            409,
            extra={"current": jsonable_encoder(current())},
        )
    obj.version += 1
