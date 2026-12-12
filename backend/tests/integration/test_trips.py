from collections.abc import AsyncIterator
from datetime import date, timedelta

import httpx
import pytest
from fastapi import FastAPI
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import Place, User
from app.modules.media.storage import FakeStorage, get_storage
from tests.conftest import client_for
from tests.factories import add_member, make_user
from tests.integration.trip_helpers import TRIPS, auth_for, create_trip, trip_body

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
    return await make_user(session, email="owner@example.com", display_name="Chủ")


async def test_create_trip_owner_member(client: httpx.AsyncClient, owner: User) -> None:
    trip = await create_trip(client, owner, name="  Đà Lạt cuối tuần  ")

    assert trip["name"] == "Đà Lạt cuối tuần"
    assert trip["province_code"] == "68"
    assert trip["start_date"] == "2027-01-01"
    assert trip["end_date"] == "2027-01-03"
    assert trip["my_role"] == "owner"
    assert trip["owner_id"] == str(owner.id)
    assert trip["version"] == 1
    assert trip["member_count"] == 1
    assert trip["member_avatars"] == [{"display_name": "Chủ", "avatar_url": None}]
    assert trip["cover_url"] is None
    assert trip["destination"] is None
    assert trip["updated_at"]

    fetched = await client.get(f"{TRIPS}/{trip['id']}", headers=auth_for(owner))
    assert fetched.status_code == 200
    assert fetched.json() == trip


async def test_create_trip_with_cover_and_destination(
    client: httpx.AsyncClient, owner: User, session: AsyncSession
) -> None:
    cover = f"covers/{owner.id}/c0ffee00-0000-4000-8000-000000000000.jpg"
    destination = {
        "google_place_id": "ChIJxyz",
        "name": "Hồ Xuân Hương",
        "address": "Đà Lạt, Lâm Đồng",
        "lat": 11.9418,
        "lng": 108.4419,
        "primary_type": "lake",
    }

    trip = await create_trip(client, owner, cover_key=cover, destination=destination)

    assert trip["cover_url"] == f"{MEDIA}/{cover}"
    place = trip["destination"]
    assert place["id"]
    assert place["google_place_id"] == "ChIJxyz"
    assert place["name"] == "Hồ Xuân Hương"
    assert (place["lat"], place["lng"]) == (11.9418, 108.4419)

    # Each trip keeps its own copy: another trip's data never overwrites this one.
    again = await create_trip(
        client, owner, destination={**destination, "name": "Hồ Xuân Hương (mới)"}
    )
    assert again["destination"]["id"] != place["id"]
    assert again["destination"]["name"] == "Hồ Xuân Hương (mới)"
    first = await client.get(f"{TRIPS}/{trip['id']}", headers=auth_for(owner))
    assert first.json()["destination"]["name"] == "Hồ Xuân Hương"
    assert await session.scalar(select(func.count()).select_from(Place)) == 2


async def test_create_trip_cover_must_belong_to_caller(
    client: httpx.AsyncClient, owner: User, session: AsyncSession
) -> None:
    other = await make_user(session)

    for key in [f"covers/{other.id}/x.jpg", f"avatars/{owner.id}/x.jpg"]:
        response = await client.post(TRIPS, json=trip_body(cover_key=key), headers=auth_for(owner))
        assert response.status_code == 400
        assert response.json()["error"]["code"] == "invalid_media_key"


@pytest.mark.parametrize(
    ("overrides", "status", "code"),
    [
        ({"name": "x" * 81}, 422, "validation_error"),
        ({"name": "   "}, 422, "validation_error"),
        ({"start_date": "2027-01-05", "end_date": "2027-01-04"}, 422, "validation_error"),
        ({"start_date": "2027-01-01", "end_date": "2027-01-31"}, 422, "validation_error"),
        ({"province_code": "99"}, 404, "province_not_found"),
    ],
)
async def test_trip_validation(
    client: httpx.AsyncClient, owner: User, overrides: dict, status: int, code: str
) -> None:
    response = await client.post(TRIPS, json=trip_body(**overrides), headers=auth_for(owner))

    assert response.status_code == status, response.text
    assert response.json()["error"]["code"] == code


async def test_trip_of_exactly_30_days_is_ok(client: httpx.AsyncClient, owner: User) -> None:
    trip = await create_trip(client, owner, start_date="2027-01-01", end_date="2027-01-30")

    assert trip["end_date"] == "2027-01-30"


async def test_list_trips_only_mine_sorted(
    client: httpx.AsyncClient, owner: User, session: AsyncSession
) -> None:
    today = date.today()

    def d(days: int) -> str:
        return (today + timedelta(days=days)).isoformat()

    far = await create_trip(client, owner, name="Xa", start_date=d(30), end_date=d(32))
    soon = await create_trip(client, owner, name="Gần", start_date=d(3), end_date=d(4))
    ongoing = await create_trip(client, owner, name="Đang đi", start_date=d(-1), end_date=d(1))
    old = await create_trip(client, owner, name="Cũ", start_date=d(-60), end_date=d(-58))
    recent = await create_trip(client, owner, name="Mới về", start_date=d(-10), end_date=d(-8))
    stranger = await make_user(session)
    await create_trip(client, stranger, name="Của người khác")
    friend = await make_user(session)
    shared = await create_trip(client, friend, name="Được mời", start_date=d(5), end_date=d(6))
    await add_member(session, shared["id"], owner, "viewer")

    response = await client.get(TRIPS, headers=auth_for(owner))

    assert response.status_code == 200
    trips = response.json()
    assert [t["id"] for t in trips] == [
        ongoing["id"],
        soon["id"],
        shared["id"],
        far["id"],
        recent["id"],
        old["id"],
    ]
    by_id = {t["id"]: t for t in trips}
    assert by_id[shared["id"]]["my_role"] == "viewer"
    assert by_id[shared["id"]]["member_count"] == 2
    assert "version" not in by_id[shared["id"]]  # summaries only


async def test_patch_trip_updates_fields(
    client: httpx.AsyncClient, owner: User, storage: FakeStorage
) -> None:
    old_cover = f"covers/{owner.id}/00000000-0000-4000-8000-000000000001.jpg"
    new_cover = f"covers/{owner.id}/00000000-0000-4000-8000-000000000002.jpg"
    trip = await create_trip(client, owner, cover_key=old_cover)

    response = await client.patch(
        f"{TRIPS}/{trip['id']}",
        json={
            "version": 1,
            "name": "Đà Lạt 3 ngày",
            "end_date": "2027-01-04",
            "cover_key": new_cover,
        },
        headers=auth_for(owner),
    )

    assert response.status_code == 200, response.text
    body = response.json()
    assert body["name"] == "Đà Lạt 3 ngày"
    assert body["start_date"] == "2027-01-01"
    assert body["end_date"] == "2027-01-04"
    assert body["version"] == 2
    assert body["cover_url"] == f"{MEDIA}/{new_cover}"
    assert storage.deleted == [old_cover]


async def test_cover_still_used_by_another_trip_is_kept(
    client: httpx.AsyncClient, owner: User, storage: FakeStorage
) -> None:
    shared = f"covers/{owner.id}/00000000-0000-4000-8000-000000000003.jpg"
    trip = await create_trip(client, owner, cover_key=shared)
    await create_trip(client, owner, cover_key=shared)

    response = await client.patch(
        f"{TRIPS}/{trip['id']}", json={"version": 1, "cover_key": None}, headers=auth_for(owner)
    )

    assert response.status_code == 200, response.text
    assert storage.deleted == []


async def test_delete_trip_removes_its_cover(
    client: httpx.AsyncClient, owner: User, storage: FakeStorage
) -> None:
    cover = f"covers/{owner.id}/00000000-0000-4000-8000-000000000004.jpg"
    trip = await create_trip(client, owner, cover_key=cover)

    response = await client.delete(f"{TRIPS}/{trip['id']}", headers=auth_for(owner))

    assert response.status_code == 204
    assert storage.deleted == [cover]


async def test_patch_trip_checks_merged_dates(client: httpx.AsyncClient, owner: User) -> None:
    trip = await create_trip(client, owner)  # 2027-01-01 .. 2027-01-03

    response = await client.patch(
        f"{TRIPS}/{trip['id']}",
        json={"version": 1, "start_date": "2027-01-05"},
        headers=auth_for(owner),
    )

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "validation_error"


async def test_patch_trip_version_conflict(client: httpx.AsyncClient, owner: User) -> None:
    trip = await create_trip(client, owner)
    url = f"{TRIPS}/{trip['id']}"

    first = await client.patch(url, json={"version": 1, "name": "A"}, headers=auth_for(owner))
    second = await client.patch(url, json={"version": 1, "name": "B"}, headers=auth_for(owner))

    assert first.status_code == 200
    assert second.status_code == 409
    error = second.json()["error"]
    assert error["code"] == "version_conflict"
    assert error["current"]["version"] == 2
    assert error["current"]["name"] == "A"


async def test_patch_trip_requires_version(client: httpx.AsyncClient, owner: User) -> None:
    trip = await create_trip(client, owner)

    response = await client.patch(
        f"{TRIPS}/{trip['id']}", json={"name": "A"}, headers=auth_for(owner)
    )

    assert response.status_code == 422


async def test_members_list(client: httpx.AsyncClient, owner: User, session: AsyncSession) -> None:
    trip = await create_trip(client, owner)
    editor = await make_user(session, display_name="Biên")
    await add_member(session, trip["id"], editor, "editor")

    response = await client.get(f"{TRIPS}/{trip['id']}/members", headers=auth_for(editor))

    assert response.status_code == 200
    members = response.json()
    assert [(m["display_name"], m["role"]) for m in members] == [
        ("Chủ", "owner"),
        ("Biên", "editor"),
    ]
    assert set(members[0]) == {"user_id", "display_name", "avatar_url", "role", "joined_at"}


async def test_unknown_trip_404(client: httpx.AsyncClient, owner: User) -> None:
    for url in [
        f"{TRIPS}/00000000-0000-4000-8000-000000000000",
        f"{TRIPS}/not-a-uuid",
    ]:
        response = await client.get(url, headers=auth_for(owner))
        assert response.status_code == 404
        assert response.json()["error"]["code"] == "trip_not_found"
