"""Shared FastAPI dependencies: the authenticated user and trip access."""

import uuid
from collections.abc import Awaitable, Callable
from dataclasses import dataclass
from typing import Annotated, Literal

from fastapi import Depends, Request
from sqlalchemy import select

from app.core.db import DbSession
from app.core.errors import AppError
from app.core.security import TokenError, decode_access_claims
from app.models import Trip, TripMember, User

UNAUTHORIZED = "Bạn cần đăng nhập để tiếp tục"


def _bearer(request: Request) -> str:
    header = request.headers.get("Authorization", "")
    scheme, _, token = header.partition(" ")
    if scheme.lower() != "bearer" or not token:
        raise AppError("unauthorized", UNAUTHORIZED, 401)
    return token


async def current_user(request: Request, session: DbSession) -> User:
    token = _bearer(request)
    secret = request.app.state.settings.jwt_secret.get_secret_value()
    try:
        claims = decode_access_claims(token, secret)
    except TokenError as exc:
        if exc.expired:
            raise AppError("token_expired", "Phiên đăng nhập đã hết hạn", 401) from exc
        raise AppError("unauthorized", UNAUTHORIZED, 401) from exc
    user = await session.get(User, claims.user_id)
    if user is None:
        raise AppError("unauthorized", UNAUTHORIZED, 401)
    # The device's refresh-token family, e.g. to keep this device signed in on password change.
    request.state.session_id = claims.session_id
    return user


CurrentUser = Annotated[User, Depends(current_user)]


def client_ip(request: Request) -> str:
    if request.app.state.settings.trust_proxy_headers:
        real_ip = request.headers.get("x-real-ip", "").strip()
        if real_ip:
            return real_ip
        forwarded = request.headers.get("x-forwarded-for", "").split(",")[0].strip()
        if forwarded:
            return forwarded
    return request.client.host if request.client else "unknown"


Role = Literal["viewer", "editor", "owner"]
ROLE_RANK: dict[str, int] = {"viewer": 0, "editor": 1, "owner": 2}


@dataclass
class TripAccess:
    trip: Trip
    member: TripMember


def trip_not_found() -> AppError:
    return AppError("trip_not_found", "Không tìm thấy chuyến đi", 404)


def forbidden() -> AppError:
    return AppError("forbidden", "Bạn không có quyền thực hiện thao tác này", 403)


def require_trip_role(min_role: Role) -> Callable[..., Awaitable[TripAccess]]:
    """Dependency for `/trips/{trip_id}/...`: 404 for non-members and deleted trips (so trip ids
    are not confirmed to strangers), 403 when the member's role is below `min_role`."""

    async def dependency(trip_id: str, user: CurrentUser, session: DbSession) -> TripAccess:
        try:
            tid = uuid.UUID(trip_id)
        except ValueError:
            raise trip_not_found() from None
        row = (
            await session.execute(
                select(Trip, TripMember)
                .join(TripMember, TripMember.trip_id == Trip.id)
                .where(Trip.id == tid, Trip.deleted_at.is_(None), TripMember.user_id == user.id)
            )
        ).one_or_none()
        if row is None:
            raise trip_not_found()
        trip, member = row
        if ROLE_RANK[member.role] < ROLE_RANK[min_role]:
            raise forbidden()
        return TripAccess(trip=trip, member=member)

    return dependency
