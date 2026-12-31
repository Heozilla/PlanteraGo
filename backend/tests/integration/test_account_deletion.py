from collections.abc import AsyncIterator
from datetime import date, timedelta

import httpx
import pytest
from fastapi import FastAPI
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import RefreshToken, Trip, User, VisitedProvince
from app.modules.auth.google import get_optional_google_verifier
from app.modules.media.storage import FakeStorage, get_storage
from app.modules.users.service import delete_account
from tests.conftest import client_for
from tests.factories import add_member, make_user
from tests.fakes import FakeGoogleVerifier
from tests.integration.test_itinerary import add_item
from tests.integration.test_journal import add_entry, photo
from tests.integration.trip_helpers import TRIPS, auth_for, create_trip

ME = "/api/v1/me"
LOGIN = "/api/v1/auth/login"
PASSWORD = "matkhau123"


@pytest.fixture
def google() -> FakeGoogleVerifier:
    return FakeGoogleVerifier()


@pytest.fixture
def storage() -> FakeStorage:
    return FakeStorage("https://media.planterago.test")


@pytest.fixture
async def client(
    app: FastAPI, google: FakeGoogleVerifier, storage: FakeStorage
) -> AsyncIterator[httpx.AsyncClient]:
    app.dependency_overrides[get_optional_google_verifier] = lambda: google
    app.dependency_overrides[get_storage] = lambda: storage
    async with client_for(app) as c:
        yield c


@pytest.fixture
async def user(session: AsyncSession) -> User:
    return await make_user(session, email="xoa@example.com", display_name="Sắp xoá")


async def delete_me(client: httpx.AsyncClient, user: User, body: dict) -> httpx.Response:
    return await client.request("DELETE", ME, json=body, headers=auth_for(user))


async def user_exists(session: AsyncSession, user: User) -> bool:
    user_id = user.id
    session.expire_all()
    return await session.get(User, user_id) is not None


async def test_delete_requires_reauth(
    client: httpx.AsyncClient, user: User, session: AsyncSession
) -> None:
    missing = await delete_me(client, user, {})
    wrong = await delete_me(client, user, {"password": "sai-mat-khau"})

    assert missing.status_code == 400
    assert missing.json()["error"]["code"] == "reauth_required"
    assert wrong.status_code == 400
    assert wrong.json()["error"]["code"] == "wrong_password"
    assert await user_exists(session, user)

    ok = await delete_me(client, user, {"password": PASSWORD})

    assert ok.status_code == 204
    assert not await user_exists(session, user)


async def test_google_only_user_reauths_with_matching_token(
    client: httpx.AsyncClient, google: FakeGoogleVerifier, session: AsyncSession
) -> None:
    user = await make_user(session, password=None, google_sub="g-me")
    other = google.add("tok-other", sub="g-someone-else", email="khac@gmail.com")
    bad = await delete_me(client, user, {"id_token": other})
    assert bad.status_code == 400
    assert bad.json()["error"]["code"] == "reauth_failed"

    unknown = await delete_me(client, user, {"id_token": "not-a-token"})
    assert unknown.status_code == 401
    assert unknown.json()["error"]["code"] == "invalid_google_token"

    password = await delete_me(client, user, {"password": "anything"})
    assert password.status_code == 400
    assert password.json()["error"]["code"] == "reauth_required"
    assert await user_exists(session, user)

    mine = google.add("tok-me", sub="g-me", email=user.email)
    assert (await delete_me(client, user, {"id_token": mine})).status_code == 204
    assert not await user_exists(session, user)


async def test_password_attempts_are_rate_limited(client: httpx.AsyncClient, user: User) -> None:
    for _ in range(5):
        await delete_me(client, user, {"password": "sai"})

    response = await delete_me(client, user, {"password": PASSWORD})

    assert response.status_code == 429


async def test_delete_transfers_owner_to_earliest_editor(
    client: httpx.AsyncClient, user: User, session: AsyncSession
) -> None:
    trip = await create_trip(client, user)
    viewer = await make_user(session)
    editor = await make_user(session)
    late_editor = await make_user(session)
    await add_member(session, trip["id"], viewer, "viewer")
    await add_member(session, trip["id"], editor, "editor")
    await add_member(session, trip["id"], late_editor, "editor")

    assert (await delete_me(client, user, {"password": PASSWORD})).status_code == 204

    fetched = (await client.get(f"{TRIPS}/{trip['id']}", headers=auth_for(editor))).json()
    assert fetched["owner_id"] == str(editor.id)
    assert fetched["my_role"] == "owner"
    members = (await client.get(f"{TRIPS}/{trip['id']}/members", headers=auth_for(editor))).json()
    assert {m["user_id"]: m["role"] for m in members} == {
        str(editor.id): "owner",
        str(viewer.id): "viewer",
        str(late_editor.id): "editor",
    }


async def test_delete_transfers_to_earliest_member_when_no_editor(
    client: httpx.AsyncClient, user: User, session: AsyncSession
) -> None:
    trip = await create_trip(client, user)
    first = await make_user(session)
    second = await make_user(session)
    await add_member(session, trip["id"], first, "viewer")
    await add_member(session, trip["id"], second, "viewer")

    await delete_me(client, user, {"password": PASSWORD})

    fetched = (await client.get(f"{TRIPS}/{trip['id']}", headers=auth_for(first))).json()
    assert fetched["owner_id"] == str(first.id)
    assert fetched["my_role"] == "owner"


async def test_delete_solo_trip_deleted(
    client: httpx.AsyncClient, user: User, session: AsyncSession, storage: FakeStorage
) -> None:
    cover = f"covers/{user.id}/bia.jpg"
    solo = await create_trip(client, user, cover_key=cover)
    removed = await create_trip(client, user, name="Đã xoá trước đó")
    await client.delete(f"{TRIPS}/{removed['id']}", headers=auth_for(user))

    assert (await delete_me(client, user, {"password": PASSWORD})).status_code == 204

    session.expire_all()
    assert await session.get(Trip, solo["id"]) is None
    assert await session.get(Trip, removed["id"]) is None
    assert cover in storage.deleted


@pytest.mark.parametrize("soft_deleted", [False, True])
async def test_delete_owner_cleans_up_journal_photos_before_trip_cascade(
    client: httpx.AsyncClient, user: User, storage: FakeStorage, soft_deleted: bool
) -> None:
    trip = await create_trip(client, user)
    keys = [photo(user, "a"), photo(user, "b")]
    await add_entry(client, trip, user, photo_keys=keys)
    if soft_deleted:
        response = await client.delete(f"{TRIPS}/{trip['id']}", headers=auth_for(user))
        assert response.status_code == 204

    assert (await delete_me(client, user, {"password": PASSWORD})).status_code == 204
    assert sorted(storage.deleted) == keys


async def test_delete_owner_only_removes_media_no_longer_in_use(
    client: httpx.AsyncClient, user: User, session: AsyncSession, storage: FakeStorage
) -> None:
    editor = await make_user(session)
    cover = f"covers/{user.id}/shared.jpg"
    kept = await create_trip(client, user, cover_key=cover)
    removed = await create_trip(client, user, cover_key=cover)
    for trip in (kept, removed):
        await add_member(session, trip["id"], editor, "editor")
    await add_entry(client, kept, user, photo_keys=[photo(user)])
    await add_entry(client, kept, editor, photo_keys=[photo(editor, "keep")])
    await add_entry(client, removed, editor, photo_keys=[photo(editor, "remove")])
    response = await client.delete(f"{TRIPS}/{removed['id']}", headers=auth_for(user))
    assert response.status_code == 204

    assert (await delete_me(client, user, {"password": PASSWORD})).status_code == 204
    assert sorted(storage.deleted) == sorted([photo(user), photo(editor, "remove")])
    journal = await client.get(f"{TRIPS}/{kept['id']}/journal", headers=auth_for(editor))
    assert journal.status_code == 200
    assert [entry["photo_keys"] for entry in journal.json()] == [[photo(editor, "keep")]]


async def test_delete_account_commit_failure_preserves_media(
    client: httpx.AsyncClient,
    user: User,
    session: AsyncSession,
    storage: FakeStorage,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    trip = await create_trip(client, user, cover_key=f"covers/{user.id}/bia.jpg")
    keys = [photo(user)]
    await add_entry(client, trip, user, photo_keys=keys)
    headers = auth_for(user)

    async def fail_commit() -> None:
        raise RuntimeError("commit failed")

    monkeypatch.setattr(session, "commit", fail_commit)
    with pytest.raises(RuntimeError, match="commit failed"):
        await delete_account(session, user, storage)
    await session.rollback()

    assert storage.deleted == []
    journal = await client.get(f"{TRIPS}/{trip['id']}/journal", headers=headers)
    assert journal.status_code == 200
    assert [entry["photo_keys"] for entry in journal.json()] == [keys]


async def test_member_trips_stay_for_others(
    client: httpx.AsyncClient, user: User, session: AsyncSession
) -> None:
    owner = await make_user(session)
    trip = await create_trip(client, owner)
    await add_member(session, trip["id"], user, "editor")

    await delete_me(client, user, {"password": PASSWORD})

    members = (await client.get(f"{TRIPS}/{trip['id']}/members", headers=auth_for(owner))).json()
    assert [m["user_id"] for m in members] == [str(owner.id)]


async def test_items_keep_with_deleted_creator(
    client: httpx.AsyncClient, user: User, session: AsyncSession
) -> None:
    owner = await make_user(session)
    trip = await create_trip(client, owner)
    await add_member(session, trip["id"], user, "editor")
    item = await add_item(client, trip, user, title="Do người sắp xoá tạo")

    await delete_me(client, user, {"password": PASSWORD})

    items = (await client.get(f"{TRIPS}/{trip['id']}/items", headers=auth_for(owner))).json()
    assert [(i["id"], i["created_by_name"]) for i in items] == [(item["id"], "Người dùng đã xoá")]


async def test_delete_removes_tokens_visited_and_avatar(
    client: httpx.AsyncClient, user: User, session: AsyncSession, storage: FakeStorage
) -> None:
    login = await client.post(LOGIN, json={"email": user.email, "password": PASSWORD})
    assert login.status_code == 200
    avatar = f"avatars/{user.id}/me.jpg"
    assert (
        await client.patch(ME, json={"avatar_key": avatar}, headers=auth_for(user))
    ).status_code == 200
    await client.put(f"{ME}/visited-provinces/56", headers=auth_for(user))
    ended = (date.today() - timedelta(days=1)).isoformat()
    await create_trip(client, user, province_code="68", start_date=ended, end_date=ended)
    await client.get(f"{ME}/visited-provinces", headers=auth_for(user))

    assert (await delete_me(client, user, {"password": PASSWORD})).status_code == 204

    assert avatar in storage.deleted
    for model in (RefreshToken, VisitedProvince):
        count = await session.scalar(
            select(func.count()).select_from(model).where(model.user_id == user.id)
        )
        assert count == 0
    again = await client.post(LOGIN, json={"email": user.email, "password": PASSWORD})
    assert again.status_code == 401
    assert again.json()["error"]["code"] == "invalid_credentials"
    refresh = await client.post(
        "/api/v1/auth/refresh", json={"refresh_token": login.json()["refresh_token"]}
    )
    assert refresh.status_code == 401
    # Old access tokens stop working too: the user no longer exists.
    assert (await client.get(ME, headers=auth_for(user))).status_code == 401


async def test_email_can_register_again(client: httpx.AsyncClient, user: User) -> None:
    await delete_me(client, user, {"password": PASSWORD})

    response = await client.post(
        "/api/v1/auth/register",
        json={"email": user.email, "password": "matkhaumoi1", "display_name": "Mới"},
    )

    assert response.status_code == 201


async def test_password_user_can_delete_without_google_configured(
    app: FastAPI, user: User, session: AsyncSession
) -> None:
    # No verifier override and no client ID configured: password re-auth still works.
    async with client_for(app) as plain:
        response = await delete_me(plain, user, {"password": PASSWORD})

    assert response.status_code == 204
    assert not await user_exists(session, user)
