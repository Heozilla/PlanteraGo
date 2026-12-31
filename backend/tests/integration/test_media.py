import re
from collections.abc import AsyncIterator
from datetime import timedelta

import httpx
import pytest
from fastapi import FastAPI
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import create_access_token
from app.models import User
from app.modules.media.storage import FakeStorage, get_storage
from tests.conftest import TEST_JWT_SECRET, client_for
from tests.factories import make_user

UPLOAD_URL = "/api/v1/media/upload-url"
UUID_RE = "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"


@pytest.fixture
def storage() -> FakeStorage:
    return FakeStorage("https://media.planterago.test")


@pytest.fixture
async def client(app: FastAPI, storage: FakeStorage) -> AsyncIterator[httpx.AsyncClient]:
    app.dependency_overrides[get_storage] = lambda: storage
    async with client_for(app) as c:
        yield c


@pytest.fixture
async def user(session: AsyncSession) -> User:
    return await make_user(session)


@pytest.fixture
def auth(user: User) -> dict[str, str]:
    token = create_access_token(user.id, TEST_JWT_SECRET, timedelta(minutes=5))
    return {"Authorization": f"Bearer {token}"}


async def test_upload_url_for_avatar(
    client: httpx.AsyncClient, auth: dict, user: User, storage: FakeStorage
) -> None:
    response = await client.post(
        UPLOAD_URL,
        json={"purpose": "avatar", "content_type": "image/jpeg", "size": 350_000},
        headers=auth,
    )

    assert response.status_code == 200, response.text
    body = response.json()
    assert re.fullmatch(f"avatars/{user.id}/u_{UUID_RE}\\.jpg", body["key"])
    assert body["public_url"] == f"https://media.planterago.test/{body['key']}"
    assert body["upload_url"]
    assert storage.presigned == [(body["key"], "image/jpeg", 350_000, 600)]


@pytest.mark.parametrize(("content_type", "ext"), [("image/png", "png"), ("image/webp", "webp")])
async def test_upload_url_for_trip_cover(
    client: httpx.AsyncClient, auth: dict, user: User, content_type: str, ext: str
) -> None:
    response = await client.post(
        UPLOAD_URL,
        json={"purpose": "trip_cover", "content_type": content_type, "size": 1_999_999},
        headers=auth,
    )

    assert response.status_code == 200
    assert re.fullmatch(f"covers/{user.id}/u_{UUID_RE}\\.{ext}", response.json()["key"])


async def test_upload_url_validates(client: httpx.AsyncClient, auth: dict) -> None:
    gif = await client.post(
        UPLOAD_URL,
        json={"purpose": "avatar", "content_type": "image/gif", "size": 1000},
        headers=auth,
    )
    assert gif.status_code == 400
    assert gif.json()["error"]["code"] == "unsupported_media_type"

    big = await client.post(
        UPLOAD_URL,
        json={"purpose": "avatar", "content_type": "image/jpeg", "size": 2_000_001},
        headers=auth,
    )
    assert big.status_code == 400
    assert big.json()["error"]["code"] == "file_too_large"

    for body in [
        {"purpose": "avatar", "content_type": "image/jpeg", "size": 0},
        {"purpose": "banner", "content_type": "image/jpeg", "size": 1000},
    ]:
        bad = await client.post(UPLOAD_URL, json=body, headers=auth)
        assert bad.status_code == 422
        assert bad.json()["error"]["code"] == "validation_error"


async def test_upload_url_requires_login(client: httpx.AsyncClient) -> None:
    response = await client.post(
        UPLOAD_URL, json={"purpose": "avatar", "content_type": "image/jpeg", "size": 1000}
    )

    assert response.status_code == 401


async def test_upload_url_rate_limited(client: httpx.AsyncClient, auth: dict) -> None:
    body = {"purpose": "avatar", "content_type": "image/jpeg", "size": 1000}
    # 120 an hour: enough for 20 journal posts with 6 photos each.
    for _ in range(120):
        assert (await client.post(UPLOAD_URL, json=body, headers=auth)).status_code == 200

    response = await client.post(UPLOAD_URL, json=body, headers=auth)

    assert response.status_code == 429
