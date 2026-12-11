"""Google ID token verification behind a small port, so tests can swap in a fake."""

import asyncio
from dataclasses import dataclass
from typing import Annotated, Protocol

from fastapi import Depends, Request
from google.auth.transport import requests as google_requests
from google.oauth2 import id_token as google_id_token

from app.core.errors import AppError

_GOOGLE_ISSUERS = {"accounts.google.com", "https://accounts.google.com"}


@dataclass(frozen=True)
class GoogleIdentity:
    sub: str
    email: str
    email_verified: bool
    name: str | None
    picture: str | None


class InvalidGoogleToken(Exception):
    """The token is malformed, expired, signed by someone else or meant for another client."""


class GoogleVerifier(Protocol):
    async def verify(self, id_token: str) -> GoogleIdentity: ...


class GoogleAuthVerifier:
    """Checks signature, expiry, issuer and audience against our OAuth client IDs."""

    def __init__(self, client_ids: list[str]) -> None:
        if not client_ids:
            raise ValueError("at least one Google client ID is required")
        self._client_ids = list(client_ids)
        # Caches Google's public certificates between calls.
        self._transport = google_requests.Request()

    async def verify(self, id_token: str) -> GoogleIdentity:
        return await asyncio.to_thread(self._verify_sync, id_token)

    def _verify_sync(self, id_token: str) -> GoogleIdentity:
        try:
            # audience=None: we check `aud` ourselves because several client IDs are valid
            # (Android + Web).
            claims = google_id_token.verify_oauth2_token(id_token, self._transport, audience=None)
        except ValueError as exc:
            raise InvalidGoogleToken(str(exc)) from exc
        if claims.get("iss") not in _GOOGLE_ISSUERS:
            raise InvalidGoogleToken("wrong issuer")
        if claims.get("aud") not in self._client_ids:
            raise InvalidGoogleToken("wrong audience")
        sub, email = claims.get("sub"), claims.get("email")
        if not sub or not email:
            raise InvalidGoogleToken("missing sub or email")
        return GoogleIdentity(
            sub=str(sub),
            email=str(email),
            email_verified=claims.get("email_verified") in (True, "true"),
            name=claims.get("name"),
            picture=claims.get("picture"),
        )


def get_google_verifier(request: Request) -> GoogleVerifier:
    """One verifier per app, built on first use. Overridden in tests."""
    state = request.app.state
    verifier = getattr(state, "google_verifier", None)
    if verifier is None:
        client_ids = state.settings.google_client_ids
        if not client_ids:
            raise AppError(
                "google_sign_in_unavailable", "Đăng nhập bằng Google tạm thời chưa khả dụng", 503
            )
        verifier = state.google_verifier = GoogleAuthVerifier(client_ids)
    return verifier


def get_optional_google_verifier(request: Request) -> GoogleVerifier | None:
    """Like get_google_verifier, but None when Google sign-in is not configured (for endpoints
    where Google is only one of the options). Overridden in tests."""
    try:
        return get_google_verifier(request)
    except AppError:
        return None


Verifier = Annotated[GoogleVerifier, Depends(get_google_verifier)]
OptionalVerifier = Annotated[GoogleVerifier | None, Depends(get_optional_google_verifier)]
