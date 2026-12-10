"""Shared FastAPI dependencies: the authenticated user."""

from typing import Annotated

from fastapi import Depends, Request

from app.core.db import DbSession
from app.core.errors import AppError
from app.core.security import TokenError, decode_access_claims
from app.models import User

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
    return request.client.host if request.client else "unknown"
