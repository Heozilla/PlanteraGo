import uuid
from collections.abc import AsyncIterator
from datetime import UTC, datetime, timedelta

import httpx
import pytest
from fastapi import FastAPI
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import User
from app.modules.media.storage import FakeStorage, get_storage
from app.modules.users.service import delete_account
from tests.conftest import client_for
from tests.factories import add_member, make_user
from tests.integration.trip_helpers import TRIPS, auth_for, create_trip

MEDIA = "https://media.planterago.test"


@pytest.fixture
def storage() -> FakeStorage:
    return FakeStorage(MEDIA)


@pytest.fixture
async def client(app: FastAPI, storage: FakeStorage) -> AsyncIterator[httpx.AsyncClient]:
    app.dependency_overrides[get_storage] = lambda: storage
    async with client_for(app) as c:
        yield c


@pytest.fixture
async def owner(session: AsyncSession) -> User:
    return await make_user(session, display_name="Chủ")


@pytest.fixture
async def trip(client: httpx.AsyncClient, owner: User) -> dict:
    return await create_trip(client, owner)


def url(trip: dict, suffix: str = "") -> str:
    return f"{TRIPS}/{trip['id']}/journal{suffix}"


def photo(user: User, name: str = "a") -> str:
    return f"journal/{user.id}/{name}.jpg"


async def add_entry(client: httpx.AsyncClient, trip: dict, user: User, **body: object) -> dict:
    payload: dict = {"day": "2027-01-02", "text": "Chiều đi dạo hồ"}
    payload.update(body)
    response = await client.post(url(trip), json=payload, headers=auth_for(user))
    assert response.status_code == 201, response.text
    return response.json()


async def add_item(client: httpx.AsyncClient, trip: dict, user: User, title: str) -> dict:
    response = await client.post(
        f"{TRIPS}/{trip['id']}/items",
        json={"day": "2027-01-02", "start_time": "09:00", "kind": "sightseeing", "title": title},
        headers=auth_for(user),
    )
    assert response.status_code == 201, response.text
    return response.json()


async def test_write_list_and_link_to_item(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    item = await add_item(client, trip, owner, "Hồ Xuân Hương")
    first = await add_entry(
        client,
        trip,
        owner,
        day="2027-01-02",
        item_id=item["id"],
        text="  Hoàng hôn đẹp  ",
        photo_keys=[photo(owner, "a"), photo(owner, "b"), photo(owner, "a")],
    )
    assert first["text"] == "Hoàng hôn đẹp"
    assert first["place_name"] == "Hồ Xuân Hương"
    assert first["photo_keys"] == [photo(owner, "a"), photo(owner, "b")]
    assert first["photo_urls"] == [f"{MEDIA}/{photo(owner, 'a')}", f"{MEDIA}/{photo(owner, 'b')}"]
    assert first["author_name"] == "Chủ"
    assert first["mine"] is True and first["can_delete"] is True

    await add_entry(client, trip, owner, day="2027-01-01", text="Tới nơi", photo_keys=[])
    listed = (await client.get(url(trip), headers=auth_for(owner))).json()
    assert [e["day"] for e in listed] == ["2027-01-01", "2027-01-02"]


async def test_memory_time_edit_order_and_legacy_client(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    legacy = await add_entry(client, trip, owner, day="2027-01-01")
    vn = datetime.fromisoformat(legacy["created_at"]).astimezone(UTC) + timedelta(hours=7)
    assert legacy["memory_time"] == vn.strftime("%H:%M")

    later = await add_entry(client, trip, owner, memory_time="23:59")
    earlier = await add_entry(client, trip, owner, memory_time="08:05")
    headers = auth_for(owner)
    listed = (await client.get(url(trip), headers=headers)).json()
    assert [e["id"] for e in listed] == [legacy["id"], earlier["id"], later["id"]]

    path = url(trip, f"/{later['id']}")
    edited = await client.patch(
        path, headers=headers, json={"day": "2027-01-01", "memory_time": "00:00"}
    )
    assert edited.json()["created_at"] == later["created_at"]
    # A phone running 1.0.9 only sends text, photos, day and item.
    await client.patch(path, headers=headers, json={"text": "Nửa đêm"})
    listed = (await client.get(url(trip), headers=headers)).json()
    saved = next(e for e in listed if e["id"] == later["id"])
    assert (saved["day"], saved["memory_time"], saved["text"]) == ("2027-01-01", "00:00", "Nửa đêm")
    for invalid in ["24:00", "09:60", "8:00", 12, None]:
        res = await client.patch(path, headers=headers, json={"memory_time": invalid})
        assert res.status_code == 422


async def test_validation(
    client: httpx.AsyncClient, session: AsyncSession, trip: dict, owner: User
) -> None:
    other = await make_user(session)
    other_trip = await create_trip(client, other)
    foreign_item = await add_item(client, other_trip, other, "Chỗ khác")
    cases = [
        {"day": "2027-01-02", "text": "  ", "photo_keys": []},
        {"day": "2027-02-01", "text": "Ngoài chuyến"},
        {"day": "2027-01-02", "text": "x", "item_id": foreign_item["id"]},
        {"day": "2027-01-02", "text": "x", "photo_keys": [photo(other)]},
        {"day": "2027-01-02", "text": "x", "photo_keys": [f"avatars/{owner.id}/a.jpg"]},
        {"day": "2027-01-02", "text": "x" * 2001},
        {"day": "2027-01-02", "photo_keys": [photo(owner, str(i)) for i in range(7)]},
    ]
    for body in cases:
        response = await client.post(url(trip), json=body, headers=auth_for(owner))
        assert response.status_code == 422, (body, response.text)


async def test_roles_author_edit_and_owner_delete(
    client: httpx.AsyncClient, session: AsyncSession, trip: dict, owner: User, storage: FakeStorage
) -> None:
    viewer = await make_user(session, display_name="Xem")
    editor = await make_user(session, display_name="Bình")
    await add_member(session, uuid.UUID(trip["id"]), viewer, "viewer")
    await add_member(session, uuid.UUID(trip["id"]), editor, "editor")

    refused = await client.post(
        url(trip), json={"day": "2027-01-02", "text": "x"}, headers=auth_for(viewer)
    )
    assert refused.status_code == 403
    seen = (await client.get(url(trip), headers=auth_for(viewer))).json()
    assert seen == []

    entry = await add_entry(
        client, trip, editor, photo_keys=[photo(editor, "a"), photo(editor, "b")]
    )
    as_owner = (await client.get(url(trip), headers=auth_for(owner))).json()[0]
    assert as_owner["mine"] is False and as_owner["can_delete"] is True
    as_viewer = (await client.get(url(trip), headers=auth_for(viewer))).json()[0]
    assert as_viewer["mine"] is False and as_viewer["can_delete"] is False

    # Only the author edits; the owner cannot rewrite someone's memory.
    for user in (owner, viewer):
        res = await client.patch(
            url(trip, f"/{entry['id']}"), json={"text": "sửa"}, headers=auth_for(user)
        )
        assert res.status_code == 403
    edited = await client.patch(
        url(trip, f"/{entry['id']}"),
        json={"text": "Đã sửa", "photo_keys": [photo(editor, "b"), photo(editor, "c")]},
        headers=auth_for(editor),
    )
    assert edited.status_code == 200, edited.text
    assert edited.json()["photo_keys"] == [photo(editor, "b"), photo(editor, "c")]
    assert storage.deleted == [photo(editor, "a")]

    cleared = await client.patch(
        url(trip, f"/{entry['id']}"), json={"text": "", "photo_keys": []}, headers=auth_for(editor)
    )
    assert cleared.status_code == 422

    assert (
        await client.delete(url(trip, f"/{entry['id']}"), headers=auth_for(viewer))
    ).status_code == 403
    assert (
        await client.delete(url(trip, f"/{entry['id']}"), headers=auth_for(owner))
    ).status_code == 204
    assert storage.deleted == [photo(editor, "a"), photo(editor, "b"), photo(editor, "c")]
    assert (await client.get(url(trip), headers=auth_for(owner))).json() == []


async def test_deleting_account_removes_own_entries_and_photos(
    client: httpx.AsyncClient, session: AsyncSession, trip: dict, owner: User
) -> None:
    editor = await make_user(session)
    await add_member(session, uuid.UUID(trip["id"]), editor, "editor")
    await add_entry(client, trip, editor, photo_keys=[photo(editor)])
    await add_entry(client, trip, owner, text="Của chủ")
    files = FakeStorage(MEDIA)

    await delete_account(session, editor, files)

    left = (await client.get(url(trip), headers=auth_for(owner))).json()
    assert [e["text"] for e in left] == ["Của chủ"]
    assert photo(editor) in files.deleted


async def test_changes_feed_flags_journal(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    async def changes(since: str) -> dict:
        res = await client.get(
            f"{TRIPS}/{trip['id']}/changes", params={"since": since}, headers=auth_for(owner)
        )
        assert res.status_code == 200, res.text
        return res.json()

    t0 = (await changes(datetime.now(UTC).isoformat()))["server_time"]
    quiet = await changes(t0)
    assert quiet["journal_changed"] is False
    await add_entry(client, trip, owner)
    after = await changes(quiet["server_time"])
    assert after["journal_changed"] is True
    assert after["expenses_changed"] is False


async def test_edit_still_works_after_item_deleted_or_trip_shortened(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    item = await add_item(client, trip, owner, "Hồ Xuân Hương")
    entry = await add_entry(client, trip, owner, day="2027-01-03", item_id=item["id"])
    deleted = await client.delete(
        f"{TRIPS}/{trip['id']}/items/{item['id']}",
        params={"version": item["version"]},
        headers=auth_for(owner),
    )
    assert deleted.status_code == 204
    trip_now = (await client.get(f"{TRIPS}/{trip['id']}", headers=auth_for(owner))).json()
    shortened = await client.patch(
        f"{TRIPS}/{trip['id']}",
        json={"end_date": "2027-01-02", "version": trip_now["version"]},
        headers=auth_for(owner),
    )
    assert shortened.status_code == 200, shortened.text

    # The app sends the whole entry back; unchanged day and link are not re-checked.
    edited = await client.patch(
        url(trip, f"/{entry['id']}"),
        json={"day": "2027-01-03", "item_id": item["id"], "text": "Sửa chữ", "photo_keys": []},
        headers=auth_for(owner),
    )
    assert edited.status_code == 200, edited.text
    assert edited.json()["place_name"] == "Hồ Xuân Hương"
    # Choosing a day outside the trip is still refused.
    moved = await client.patch(
        url(trip, f"/{entry['id']}"), json={"day": "2027-01-05"}, headers=auth_for(owner)
    )
    assert moved.status_code == 422


async def test_photo_cannot_be_shared_between_entries(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    first = await add_entry(client, trip, owner, photo_keys=[photo(owner, "a")])
    again = await client.post(
        url(trip),
        json={"day": "2027-01-02", "text": "x", "photo_keys": [photo(owner, "a")]},
        headers=auth_for(owner),
    )
    assert again.status_code == 422
    # Saving the same entry with its own photo is fine.
    same = await client.patch(
        url(trip, f"/{first['id']}"),
        json={"text": "Sửa", "photo_keys": [photo(owner, "a"), photo(owner, "b")]},
        headers=auth_for(owner),
    )
    assert same.status_code == 200, same.text


async def test_discard_deletes_only_unused_own_uploads(
    client: httpx.AsyncClient, session: AsyncSession, trip: dict, owner: User, storage: FakeStorage
) -> None:
    other = await make_user(session)
    await add_entry(client, trip, owner, photo_keys=[photo(owner, "used")])
    response = await client.post(
        "/api/v1/media/discard",
        json={
            "keys": [
                photo(owner, "used"),
                photo(owner, "left"),
                photo(other, "theirs"),
                f"avatars/{owner.id}/a.jpg",
            ]
        },
        headers=auth_for(owner),
    )
    assert response.status_code == 204
    assert storage.deleted == [photo(owner, "left")]
