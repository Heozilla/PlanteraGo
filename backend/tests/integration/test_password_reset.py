import re
from collections.abc import AsyncIterator
from datetime import UTC, datetime, timedelta

import httpx
import pytest
from fastapi import FastAPI
from sqlalchemy import update
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import PasswordResetCode
from app.modules.auth.email import get_email_sender
from tests.conftest import client_for
from tests.factories import make_user
from tests.fakes import FakeEmailSender

FORGOT = "/api/v1/auth/password/forgot"
RESET = "/api/v1/auth/password/reset"
LOGIN = "/api/v1/auth/login"
REFRESH = "/api/v1/auth/refresh"
SUBJECT = "Mã khôi phục mật khẩu PlanteraGo"


@pytest.fixture
def mailbox() -> FakeEmailSender:
    return FakeEmailSender()


@pytest.fixture
async def client(app: FastAPI, mailbox: FakeEmailSender) -> AsyncIterator[httpx.AsyncClient]:
    app.dependency_overrides[get_email_sender] = lambda: mailbox
    async with client_for(app) as c:
        yield c


def code_in(text: str) -> str:
    match = re.search(r"\b(\d{6})\b", text)
    assert match, text
    return match.group(1)


async def forgot(client: httpx.AsyncClient, mailbox: FakeEmailSender, email: str) -> str:
    response = await client.post(FORGOT, json={"email": email})
    assert response.status_code == 202, response.text
    return code_in(mailbox.sent[-1].text)


def wrong(code: str) -> str:
    return f"{(int(code) + 1) % 10**6:06d}"


async def reset(client: httpx.AsyncClient, code: str, email: str = "an@example.com"):
    return await client.post(
        RESET, json={"email": email, "code": code, "new_password": "matkhaumoi1"}
    )


async def test_forgot_unknown_email_still_202_and_sends_nothing(
    client: httpx.AsyncClient, mailbox: FakeEmailSender
) -> None:
    response = await client.post(FORGOT, json={"email": "khongco@example.com"})

    assert response.status_code == 202
    assert mailbox.sent == []


async def test_forgot_sends_6_digit_code(
    client: httpx.AsyncClient, mailbox: FakeEmailSender, session: AsyncSession
) -> None:
    await make_user(session, email="an@example.com")

    response = await client.post(FORGOT, json={"email": " AN@example.com "})

    assert response.status_code == 202
    assert len(mailbox.sent) == 1
    message = mailbox.sent[0]
    assert message.to == "an@example.com"
    assert message.subject == SUBJECT
    code = code_in(message.text)
    assert message.html is not None and code in message.html


async def test_forgot_same_response_for_known_and_unknown_email(
    client: httpx.AsyncClient, session: AsyncSession
) -> None:
    await make_user(session, email="an@example.com")

    known = await client.post(FORGOT, json={"email": "an@example.com"})
    unknown = await client.post(FORGOT, json={"email": "khongco@example.com"})

    assert known.status_code == unknown.status_code == 202
    assert known.json() == unknown.json()


async def test_reset_with_code_sets_password_and_revokes_tokens(
    client: httpx.AsyncClient, mailbox: FakeEmailSender, session: AsyncSession
) -> None:
    await make_user(session, email="an@example.com", password="matkhau123")
    tokens = (
        await client.post(LOGIN, json={"email": "an@example.com", "password": "matkhau123"})
    ).json()
    code = await forgot(client, mailbox, "an@example.com")

    response = await reset(client, code)

    assert response.status_code == 204
    old_session = await client.post(REFRESH, json={"refresh_token": tokens["refresh_token"]})
    assert old_session.status_code == 401
    old = await client.post(LOGIN, json={"email": "an@example.com", "password": "matkhau123"})
    assert old.status_code == 401
    new = await client.post(LOGIN, json={"email": "an@example.com", "password": "matkhaumoi1"})
    assert new.status_code == 200
    # A code works only once.
    again = await reset(client, code)
    assert again.status_code == 400
    assert again.json()["error"]["code"] == "invalid_code"


async def test_reset_sets_first_password_for_google_only_account(
    client: httpx.AsyncClient, mailbox: FakeEmailSender, session: AsyncSession
) -> None:
    await make_user(session, email="an@example.com", password=None, google_sub="g-1")
    code = await forgot(client, mailbox, "an@example.com")

    assert (await reset(client, code)).status_code == 204
    login = await client.post(LOGIN, json={"email": "an@example.com", "password": "matkhaumoi1"})
    assert login.status_code == 200


async def test_reset_wrong_code_5_attempts_then_locked(
    client: httpx.AsyncClient, mailbox: FakeEmailSender, session: AsyncSession
) -> None:
    await make_user(session, email="an@example.com")
    code = await forgot(client, mailbox, "an@example.com")

    for _ in range(5):
        response = await reset(client, wrong(code))
        assert response.status_code == 400
        assert response.json()["error"]["code"] == "invalid_code"

    locked = await reset(client, code)
    assert locked.status_code == 400
    assert locked.json()["error"]["code"] == "code_locked"


async def test_reset_expired_code(
    client: httpx.AsyncClient, mailbox: FakeEmailSender, session: AsyncSession
) -> None:
    await make_user(session, email="an@example.com")
    code = await forgot(client, mailbox, "an@example.com")
    await session.execute(
        update(PasswordResetCode).values(expires_at=datetime.now(UTC) - timedelta(seconds=1))
    )
    await session.commit()

    response = await reset(client, code)

    assert response.status_code == 400
    assert response.json()["error"]["code"] == "invalid_code"


async def test_reset_unknown_email_invalid_code(client: httpx.AsyncClient) -> None:
    response = await reset(client, "123456", email="khongco@example.com")

    assert response.status_code == 400
    assert response.json()["error"]["code"] == "invalid_code"


async def test_reset_rejects_malformed_code(client: httpx.AsyncClient) -> None:
    response = await reset(client, "12ab56")

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "validation_error"


async def test_new_code_invalidates_previous(
    client: httpx.AsyncClient, mailbox: FakeEmailSender, session: AsyncSession
) -> None:
    await make_user(session, email="an@example.com")
    first = await forgot(client, mailbox, "an@example.com")
    second = await forgot(client, mailbox, "an@example.com")
    if first == second:  # 1-in-a-million collision: nothing to prove
        pytest.skip("codes collided")

    stale = await reset(client, first)
    assert stale.status_code == 400
    assert stale.json()["error"]["code"] == "invalid_code"
    assert (await reset(client, second)).status_code == 204


async def test_forgot_rate_limited(
    client: httpx.AsyncClient, mailbox: FakeEmailSender, session: AsyncSession
) -> None:
    await make_user(session, email="an@example.com")
    for _ in range(3):
        assert (await client.post(FORGOT, json={"email": "an@example.com"})).status_code == 202

    known = await client.post(FORGOT, json={"email": "an@example.com"})
    for _ in range(3):
        await client.post(FORGOT, json={"email": "khongco@example.com"})
    unknown = await client.post(FORGOT, json={"email": "khongco@example.com"})

    assert known.status_code == unknown.status_code == 429
    assert known.json() == unknown.json()
    assert known.json()["error"]["code"] == "rate_limited"
    assert len(mailbox.sent) == 3
