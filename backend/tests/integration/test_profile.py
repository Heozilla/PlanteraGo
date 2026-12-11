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

PROVINCES = "/api/v1/provinces"
ME = "/api/v1/me"
VISITED = "/api/v1/me/visited-provinces"
LOGIN = "/api/v1/auth/login"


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
    return await make_user(session, email="an@example.com", display_name="An")


@pytest.fixture
def auth(user: User) -> dict[str, str]:
    token = create_access_token(user.id, TEST_JWT_SECRET, timedelta(minutes=5))
    return {"Authorization": f"Bearer {token}"}


async def test_provinces_list_has_34(client: httpx.AsyncClient) -> None:
    response = await client.get(PROVINCES)

    assert response.status_code == 200
    provinces = response.json()
    assert len(provinces) == 34
    assert provinces[0] == {"code": "01", "name": "Thành phố Hà Nội", "slug": "ha-noi"}
    names = {p["name"] for p in provinces}
    assert {"Thành phố Hà Nội", "Thành phố Hồ Chí Minh", "Tỉnh Cà Mau"} <= names
    assert [p["code"] for p in provinces] == sorted(p["code"] for p in provinces)


async def test_patch_me_display_name(client: httpx.AsyncClient, auth: dict) -> None:
    response = await client.patch(ME, json={"display_name": "  Bình Trần  "}, headers=auth)

    assert response.status_code == 200
    assert response.json()["display_name"] == "Bình Trần"
    assert (await client.get(ME, headers=auth)).json()["display_name"] == "Bình Trần"

    for bad in ["   ", "x" * 61]:
        bad_response = await client.patch(ME, json={"display_name": bad}, headers=auth)
        assert bad_response.status_code == 422
        assert bad_response.json()["error"]["code"] == "validation_error"


async def test_patch_me_avatar_key_must_belong_to_user(
    client: httpx.AsyncClient, auth: dict, session: AsyncSession
) -> None:
    other = await make_user(session)
    for key in [
        f"avatars/{other.id}/a.jpg",
        "covers/whatever.jpg",
        "../avatars/x.jpg",
    ]:
        response = await client.patch(ME, json={"avatar_key": key}, headers=auth)
        assert response.status_code == 400, key
        assert response.json()["error"]["code"] == "invalid_media_key"


async def test_patch_me_avatar_sets_url_everywhere_and_cleans_up(
    client: httpx.AsyncClient, auth: dict, user: User, storage: FakeStorage
) -> None:
    first = f"avatars/{user.id}/first.jpg"
    second = f"avatars/{user.id}/second.jpg"

    response = await client.patch(ME, json={"avatar_key": first}, headers=auth)
    assert response.status_code == 200
    assert response.json()["avatar_url"] == f"https://media.planterago.test/{first}"

    # Login responses carry the avatar too.
    login = await client.post(LOGIN, json={"email": "an@example.com", "password": "matkhau123"})
    assert login.json()["user"]["avatar_url"] == f"https://media.planterago.test/{first}"

    # Replacing deletes the old file; the name is untouched.
    response = await client.patch(ME, json={"avatar_key": second}, headers=auth)
    assert response.json()["display_name"] == "An"
    assert storage.deleted == [first]

    # null removes the avatar.
    response = await client.patch(ME, json={"avatar_key": None}, headers=auth)
    assert response.json()["avatar_url"] is None
    assert storage.deleted == [first, second]


async def test_visited_put_delete_idempotent(client: httpx.AsyncClient, auth: dict) -> None:
    assert (await client.put(f"{VISITED}/79", headers=auth)).status_code == 204
    assert (await client.put(f"{VISITED}/79", headers=auth)).status_code == 204
    assert (await client.put(f"{VISITED}/01", headers=auth)).status_code == 204

    visited = (await client.get(VISITED, headers=auth)).json()
    assert visited == [
        {"province_code": "01", "source": "manual", "trip_id": None},
        {"province_code": "79", "source": "manual", "trip_id": None},
    ]

    assert (await client.delete(f"{VISITED}/79", headers=auth)).status_code == 204
    assert (await client.delete(f"{VISITED}/79", headers=auth)).status_code == 204
    assert [v["province_code"] for v in (await client.get(VISITED, headers=auth)).json()] == ["01"]


async def test_visited_unknown_province_404(client: httpx.AsyncClient, auth: dict) -> None:
    for method in (client.put, client.delete):
        response = await method(f"{VISITED}/99", headers=auth)
        assert response.status_code == 404
        assert response.json()["error"]["code"] == "province_not_found"


async def test_visited_is_per_user(
    client: httpx.AsyncClient, auth: dict, session: AsyncSession
) -> None:
    other = await make_user(session)
    other_auth = {
        "Authorization": "Bearer "
        + create_access_token(other.id, TEST_JWT_SECRET, timedelta(minutes=5))
    }
    await client.put(f"{VISITED}/79", headers=auth)

    assert (await client.get(VISITED, headers=other_auth)).json() == []


async def test_profile_endpoints_require_login(client: httpx.AsyncClient) -> None:
    for response in [
        await client.patch(ME, json={"display_name": "X"}),
        await client.get(VISITED),
        await client.put(f"{VISITED}/79"),
    ]:
        assert response.status_code == 401
