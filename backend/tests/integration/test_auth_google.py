from collections.abc import AsyncIterator

import httpx
import pytest
from fastapi import FastAPI
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import User
from app.modules.auth.google import get_google_verifier
from tests.conftest import client_for
from tests.factories import make_user
from tests.fakes import FakeGoogleVerifier

GOOGLE = "/api/v1/auth/google"
LOGIN = "/api/v1/auth/login"


@pytest.fixture
def google() -> FakeGoogleVerifier:
    return FakeGoogleVerifier()


@pytest.fixture
async def client(app: FastAPI, google: FakeGoogleVerifier) -> AsyncIterator[httpx.AsyncClient]:
    app.dependency_overrides[get_google_verifier] = lambda: google
    async with client_for(app) as c:
        yield c


async def user_count(session: AsyncSession) -> int:
    return await session.scalar(select(func.count()).select_from(User)) or 0


async def test_google_creates_user(
    client: httpx.AsyncClient, google: FakeGoogleVerifier, session: AsyncSession
) -> None:
    token = google.add("tok-1", sub="g-1", email="An@Gmail.com", name="  An Nguyễn  ")

    response = await client.post(GOOGLE, json={"id_token": token})

    assert response.status_code == 200, response.text
    body = response.json()
    assert body["access_token"] and body["refresh_token"]
    user = body["user"]
    assert user["email"] == "an@gmail.com"
    assert user["display_name"] == "An Nguyễn"
    assert user["has_password"] is False
    assert user["has_google"] is True
    assert user["accepted_terms_version"] is None
    headers = {"Authorization": f"Bearer {body['access_token']}"}
    denied = await client.patch("/api/v1/me", json={"display_name": "Mai"}, headers=headers)
    assert denied.status_code == 403
    accepted = await client.post(
        "/api/v1/me/terms/accept", json={"version": user["terms_version"]}, headers=headers
    )
    assert accepted.status_code == 200
    again = await client.post(GOOGLE, json={"id_token": token})
    assert again.json()["user"]["terms_accepted_at"] == accepted.json()["terms_accepted_at"]
    assert await user_count(session) == 1


async def test_google_returning_user_signs_in_same_account(
    client: httpx.AsyncClient, google: FakeGoogleVerifier, session: AsyncSession
) -> None:
    google.add("tok-1", sub="g-1", email="an@gmail.com")
    first = (await client.post(GOOGLE, json={"id_token": "tok-1"})).json()

    second = await client.post(GOOGLE, json={"id_token": "tok-1"})

    assert second.status_code == 200
    assert second.json()["user"]["id"] == first["user"]["id"]
    assert await user_count(session) == 1


async def test_google_display_name_falls_back_to_email(
    client: httpx.AsyncClient, google: FakeGoogleVerifier
) -> None:
    google.add("tok-1", sub="g-1", email="binh.tran@gmail.com", name=None)

    response = await client.post(GOOGLE, json={"id_token": "tok-1"})

    assert response.json()["user"]["display_name"] == "binh.tran"


async def test_google_links_existing_email(
    client: httpx.AsyncClient, google: FakeGoogleVerifier, session: AsyncSession
) -> None:
    existing = await make_user(session, email="an@example.com", password="matkhau123")
    google.add("tok-1", sub="g-1", email="AN@example.com", email_verified=True)

    response = await client.post(GOOGLE, json={"id_token": "tok-1"})

    assert response.status_code == 200, response.text
    user = response.json()["user"]
    assert user["id"] == str(existing.id)
    assert user["has_google"] is True
    assert user["has_password"] is True
    assert await user_count(session) == 1
    # The password still works after linking.
    login = await client.post(LOGIN, json={"email": "an@example.com", "password": "matkhau123"})
    assert login.status_code == 200


async def test_google_email_linked_to_other_google_account_409(
    client: httpx.AsyncClient, google: FakeGoogleVerifier, session: AsyncSession
) -> None:
    await make_user(session, email="an@example.com", google_sub="g-old")
    google.add("tok-1", sub="g-new", email="an@example.com")

    response = await client.post(GOOGLE, json={"id_token": "tok-1"})

    assert response.status_code == 409
    assert response.json()["error"]["code"] == "google_account_conflict"


async def test_google_unverified_email_rejected(
    client: httpx.AsyncClient, google: FakeGoogleVerifier, session: AsyncSession
) -> None:
    google.add("tok-1", sub="g-1", email="an@example.com", email_verified=False)

    response = await client.post(GOOGLE, json={"id_token": "tok-1"})

    assert response.status_code == 401
    assert response.json()["error"]["code"] == "google_email_unverified"
    assert await user_count(session) == 0


async def test_google_invalid_token_401(client: httpx.AsyncClient) -> None:
    response = await client.post(GOOGLE, json={"id_token": "not-a-real-token"})

    assert response.status_code == 401
    assert response.json()["error"]["code"] == "invalid_google_token"


GOOGLE_IP_LIMIT = 60


async def test_google_rate_limited(client: httpx.AsyncClient) -> None:
    for _ in range(GOOGLE_IP_LIMIT):
        await client.post(GOOGLE, json={"id_token": "bad"})

    response = await client.post(GOOGLE, json={"id_token": "bad"})

    assert response.status_code == 429
    assert response.json()["error"]["code"] == "rate_limited"


async def test_google_without_client_ids_is_unavailable(app_with, session: AsyncSession) -> None:
    # No override: the real verifier is used, and no client ID is configured.
    app = app_with(google_client_ids=[])
    async with client_for(app) as c:
        response = await c.post(GOOGLE, json={"id_token": "anything"})

    assert response.status_code == 503
    assert response.json()["error"]["code"] == "google_sign_in_unavailable"
