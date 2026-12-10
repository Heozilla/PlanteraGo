from datetime import timedelta

import httpx
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import create_access_token
from tests.conftest import TEST_JWT_SECRET
from tests.factories import make_user

LOGIN = "/api/v1/auth/login"
REFRESH = "/api/v1/auth/refresh"
CHANGE = "/api/v1/auth/password/change"
ME = "/api/v1/me"


def bearer(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


async def login(client: httpx.AsyncClient, password: str = "matkhau123") -> dict:
    response = await client.post(LOGIN, json={"email": "an@example.com", "password": password})
    assert response.status_code == 200, response.text
    return response.json()


async def test_change_password_requires_current(
    client: httpx.AsyncClient, session: AsyncSession
) -> None:
    await make_user(session, email="an@example.com", password="matkhau123")
    this_device = await login(client)
    other_device = await login(client)

    wrong = await client.post(
        CHANGE,
        json={"current_password": "saimatkhau", "new_password": "matkhaumoi1"},
        headers=bearer(this_device["access_token"]),
    )
    assert wrong.status_code == 400
    assert wrong.json()["error"]["code"] == "wrong_password"

    missing = await client.post(
        CHANGE,
        json={"new_password": "matkhaumoi1"},
        headers=bearer(this_device["access_token"]),
    )
    assert missing.status_code == 400
    assert missing.json()["error"]["code"] == "wrong_password"

    ok = await client.post(
        CHANGE,
        json={"current_password": "matkhau123", "new_password": "matkhaumoi1"},
        headers=bearer(this_device["access_token"]),
    )
    assert ok.status_code == 204

    # Other sessions are signed out; this device keeps its session.
    other = await client.post(REFRESH, json={"refresh_token": other_device["refresh_token"]})
    assert other.status_code == 401
    mine = await client.post(REFRESH, json={"refresh_token": this_device["refresh_token"]})
    assert mine.status_code == 200

    old = await client.post(LOGIN, json={"email": "an@example.com", "password": "matkhau123"})
    assert old.status_code == 401
    await login(client, "matkhaumoi1")


async def test_set_password_for_google_only_account(
    client: httpx.AsyncClient, session: AsyncSession
) -> None:
    user = await make_user(session, email="an@example.com", password=None, google_sub="g-1")
    access = create_access_token(user.id, TEST_JWT_SECRET, timedelta(minutes=5))

    response = await client.post(
        CHANGE, json={"new_password": "matkhaumoi1"}, headers=bearer(access)
    )

    assert response.status_code == 204
    me = await client.get(ME, headers=bearer(access))
    assert me.json()["has_password"] is True
    assert me.json()["has_google"] is True
    await login(client, "matkhaumoi1")


async def test_change_password_rejects_short_new_password(
    client: httpx.AsyncClient, session: AsyncSession
) -> None:
    await make_user(session, email="an@example.com", password="matkhau123")
    tokens = await login(client)

    response = await client.post(
        CHANGE,
        json={"current_password": "matkhau123", "new_password": "1234567"},
        headers=bearer(tokens["access_token"]),
    )

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "validation_error"


async def test_change_password_requires_login(client: httpx.AsyncClient) -> None:
    response = await client.post(CHANGE, json={"new_password": "matkhaumoi1"})

    assert response.status_code == 401
    assert response.json()["error"]["code"] == "unauthorized"
