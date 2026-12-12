import uuid
from datetime import timedelta

import httpx
from sqlalchemy import func, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import create_access_token, hash_token
from app.models import RefreshToken
from tests.conftest import TEST_JWT_SECRET

REGISTER = "/api/v1/auth/register"
LOGIN = "/api/v1/auth/login"
REFRESH = "/api/v1/auth/refresh"
LOGOUT = "/api/v1/auth/logout"
ME = "/api/v1/me"


async def register(client: httpx.AsyncClient, email: str = "an@example.com") -> dict:
    response = await client.post(
        REGISTER, json={"email": email, "password": "matkhau123", "display_name": "An"}
    )
    assert response.status_code == 201, response.text
    return response.json()


def bearer(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


async def test_register_returns_tokens_and_me(client: httpx.AsyncClient) -> None:
    response = await client.post(
        REGISTER,
        json={"email": " An@Example.com ", "password": "matkhau123", "display_name": " An "},
    )

    assert response.status_code == 201
    body = response.json()
    assert body["expires_in"] == 15 * 60
    assert body["refresh_token"]
    assert body["user"]["email"] == "an@example.com"
    assert body["user"]["display_name"] == "An"
    assert body["user"]["has_password"] is True
    assert body["user"]["has_google"] is False
    assert body["user"]["avatar_url"] is None

    me = await client.get(ME, headers=bearer(body["access_token"]))
    assert me.status_code == 200
    assert me.json()["id"] == body["user"]["id"]


async def test_register_duplicate_email_409(client: httpx.AsyncClient) -> None:
    await register(client, "an@example.com")

    response = await client.post(
        REGISTER, json={"email": "AN@example.com", "password": "matkhau123", "display_name": "B"}
    )

    assert response.status_code == 409
    assert response.json()["error"]["code"] == "email_taken"


async def test_register_short_password_422(client: httpx.AsyncClient) -> None:
    response = await client.post(
        REGISTER, json={"email": "an@example.com", "password": "1234567", "display_name": "An"}
    )

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "validation_error"


async def test_login_success_returns_new_tokens(client: httpx.AsyncClient) -> None:
    await register(client)

    response = await client.post(LOGIN, json={"email": "AN@example.com", "password": "matkhau123"})

    assert response.status_code == 200
    assert response.json()["user"]["email"] == "an@example.com"


async def test_login_wrong_password_401(client: httpx.AsyncClient) -> None:
    await register(client)

    wrong = await client.post(LOGIN, json={"email": "an@example.com", "password": "sai-mat-khau"})
    unknown = await client.post(LOGIN, json={"email": "ai@example.com", "password": "matkhau123"})

    for response in (wrong, unknown):
        assert response.status_code == 401
        assert response.json()["error"]["code"] == "invalid_credentials"
    assert wrong.json()["error"]["message"] == unknown.json()["error"]["message"]


async def test_refresh_rotates(client: httpx.AsyncClient) -> None:
    first = await register(client)

    rotated = await client.post(REFRESH, json={"refresh_token": first["refresh_token"]})
    assert rotated.status_code == 200
    second = rotated.json()
    assert second["refresh_token"] != first["refresh_token"]

    me = await client.get(ME, headers=bearer(second["access_token"]))
    assert me.status_code == 200

    # Once the new token has been used, the old one is dead (no lost-response grace).
    assert (
        await client.post(REFRESH, json={"refresh_token": second["refresh_token"]})
    ).status_code == 200
    old = await client.post(REFRESH, json={"refresh_token": first["refresh_token"]})
    assert old.status_code == 401
    assert old.json()["error"]["code"] == "invalid_refresh"


async def test_refresh_reuse_revokes_family(client: httpx.AsyncClient) -> None:
    first = await register(client)
    second = (await client.post(REFRESH, json={"refresh_token": first["refresh_token"]})).json()
    # The device received `second` and used it, so `first` can no longer be a lost response.
    third = (await client.post(REFRESH, json={"refresh_token": second["refresh_token"]})).json()

    reuse = await client.post(REFRESH, json={"refresh_token": first["refresh_token"]})
    assert reuse.status_code == 401

    newest = await client.post(REFRESH, json={"refresh_token": third["refresh_token"]})
    assert newest.status_code == 401
    assert newest.json()["error"]["code"] == "invalid_refresh"


async def test_refresh_retry_after_lost_response_is_allowed(client: httpx.AsyncClient) -> None:
    """Weak signal: the server rotated the token but the app never got the answer, so it sends
    the old token again. Within a short grace period that is a retry, not theft."""
    first = await register(client)
    lost = (await client.post(REFRESH, json={"refresh_token": first["refresh_token"]})).json()

    retry = await client.post(REFRESH, json={"refresh_token": first["refresh_token"]})

    assert retry.status_code == 200, retry.text
    fresh = retry.json()
    me = await client.get(ME, headers=bearer(fresh["access_token"]))
    assert me.status_code == 200
    # Only the newest token of the device stays valid.
    assert (
        await client.post(REFRESH, json={"refresh_token": lost["refresh_token"]})
    ).status_code == 401
    assert (
        await client.post(REFRESH, json={"refresh_token": fresh["refresh_token"]})
    ).status_code == 401  # the stray reuse just above revoked the family


async def test_refresh_reuse_after_grace_revokes_family(
    client: httpx.AsyncClient, session: AsyncSession
) -> None:
    first = await register(client)
    second = (await client.post(REFRESH, json={"refresh_token": first["refresh_token"]})).json()
    await session.execute(
        update(RefreshToken)
        .where(RefreshToken.token_hash == hash_token(first["refresh_token"]))
        .values(revoked_at=func.now() - timedelta(minutes=5))
    )
    await session.commit()

    reuse = await client.post(REFRESH, json={"refresh_token": first["refresh_token"]})
    assert reuse.status_code == 401
    newest = await client.post(REFRESH, json={"refresh_token": second["refresh_token"]})
    assert newest.status_code == 401


async def test_refresh_unknown_token_401(client: httpx.AsyncClient) -> None:
    response = await client.post(REFRESH, json={"refresh_token": "khong-ton-tai"})

    assert response.status_code == 401
    assert response.json()["error"]["code"] == "invalid_refresh"


async def test_expired_access_401_token_expired(client: httpx.AsyncClient) -> None:
    body = await register(client)
    expired = create_access_token(
        uuid.UUID(body["user"]["id"]), TEST_JWT_SECRET, timedelta(seconds=-5)
    )

    response = await client.get(ME, headers=bearer(expired))

    assert response.status_code == 401
    assert response.json()["error"]["code"] == "token_expired"


async def test_me_without_token_401(client: httpx.AsyncClient) -> None:
    missing = await client.get(ME)
    garbage = await client.get(ME, headers=bearer("not-a-jwt"))

    assert missing.status_code == 401
    assert missing.json()["error"]["code"] == "unauthorized"
    assert garbage.json()["error"]["code"] == "unauthorized"


async def test_logout_revokes_refresh(client: httpx.AsyncClient) -> None:
    body = await register(client)

    out = await client.post(
        LOGOUT, json={"refresh_token": body["refresh_token"]}, headers=bearer(body["access_token"])
    )
    assert out.status_code == 204

    response = await client.post(REFRESH, json={"refresh_token": body["refresh_token"]})
    assert response.status_code == 401


async def test_login_rate_limited(client: httpx.AsyncClient) -> None:
    await register(client)

    statuses = []
    for _ in range(11):
        response = await client.post(LOGIN, json={"email": "an@example.com", "password": "sai"})
        statuses.append(response.status_code)

    assert statuses[:10] == [401] * 10
    assert statuses[10] == 429
    assert response.json()["error"]["code"] == "rate_limited"
    assert "Retry-After" in response.headers
