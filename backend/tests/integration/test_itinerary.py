import httpx
import pytest
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import Place, User
from tests.factories import add_member, make_user
from tests.integration.trip_helpers import TRIPS, auth_for, create_trip

# Trip runs 2027-01-01 .. 2027-01-03 (see trip_helpers.trip_body).


@pytest.fixture
async def owner(session: AsyncSession) -> User:
    return await make_user(session, display_name="Chủ")


@pytest.fixture
async def trip(client: httpx.AsyncClient, owner: User) -> dict:
    return await create_trip(client, owner)


def item_body(**overrides: object) -> dict:
    body: dict = {
        "day": "2027-01-01",
        "start_time": "08:00",
        "end_time": "09:30",
        "kind": "food",
        "title": "Ăn sáng bánh căn",
        "place": None,
        "note": "Gần chợ",
        "est_cost_vnd": 50000,
    }
    body.update(overrides)
    return body


async def add_item(client: httpx.AsyncClient, trip: dict, user: User, **overrides: object) -> dict:
    response = await client.post(
        f"{TRIPS}/{trip['id']}/items", json=item_body(**overrides), headers=auth_for(user)
    )
    assert response.status_code == 201, response.text
    return response.json()


async def test_create_item(client: httpx.AsyncClient, trip: dict, owner: User) -> None:
    item = await add_item(client, trip, owner)

    assert item["day"] == "2027-01-01"
    assert item["start_time"] == "08:00"
    assert item["end_time"] == "09:30"
    assert item["kind"] == "food"
    assert item["title"] == "Ăn sáng bánh căn"
    assert item["note"] == "Gần chợ"
    assert item["est_cost_vnd"] == 50000
    assert item["place"] is None
    assert item["created_by_name"] == "Chủ"
    assert item["version"] == 1
    assert item["updated_at"]


@pytest.mark.parametrize(
    ("overrides", "code"),
    [
        ({"day": "2026-12-31"}, "day_out_of_range"),
        ({"day": "2027-01-04"}, "day_out_of_range"),
        ({"start_time": "10:00", "end_time": "09:00"}, "validation_error"),
        ({"start_time": "25:00"}, "validation_error"),
        ({"title": ""}, "validation_error"),
        ({"title": "x" * 121}, "validation_error"),
        ({"est_cost_vnd": -1}, "validation_error"),
        ({"kind": "party"}, "validation_error"),
    ],
)
async def test_create_item_validation(
    client: httpx.AsyncClient, trip: dict, owner: User, overrides: dict, code: str
) -> None:
    response = await client.post(
        f"{TRIPS}/{trip['id']}/items", json=item_body(**overrides), headers=auth_for(owner)
    )

    assert response.status_code == 422, response.text
    assert response.json()["error"]["code"] == code


async def test_item_optional_fields(client: httpx.AsyncClient, trip: dict, owner: User) -> None:
    item = await add_item(
        client, trip, owner, end_time=None, note=None, est_cost_vnd=None, title="  Đi bộ  "
    )

    assert item["end_time"] is None
    assert item["note"] is None
    assert item["est_cost_vnd"] is None
    assert item["title"] == "Đi bộ"


async def test_items_sorted_by_day_then_start_time(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    await add_item(
        client, trip, owner, day="2027-01-02", start_time="07:00", end_time=None, title="C"
    )
    await add_item(
        client, trip, owner, day="2027-01-01", start_time="14:00", end_time=None, title="B"
    )
    await add_item(client, trip, owner, day="2027-01-01", start_time="08:00", title="A")

    response = await client.get(f"{TRIPS}/{trip['id']}/items", headers=auth_for(owner))

    assert response.status_code == 200
    assert [i["title"] for i in response.json()] == ["A", "B", "C"]


async def test_item_with_place_upserts_once(
    client: httpx.AsyncClient, trip: dict, owner: User, session: AsyncSession
) -> None:
    place = {"google_place_id": "ChIJabc", "name": "Chợ Đà Lạt", "lat": 11.94, "lng": 108.43}

    first = await add_item(client, trip, owner, place=place)
    second = await add_item(client, trip, owner, place=place, title="Lại đi chợ")

    assert first["place"]["id"] == second["place"]["id"]
    assert first["place"]["name"] == "Chợ Đà Lạt"
    assert await session.scalar(select(func.count()).select_from(Place)) == 1


async def test_item_with_long_vietmap_ref_id(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    # VIETMAP ref ids are opaque base64 strings, often longer than 255 characters.
    ref_id = "auto:" + "RAkPYywrD3QVV3AkC2lwDQ" * 40
    place = {"google_place_id": ref_id, "name": "Chợ Đà Lạt", "lat": 11.94, "lng": 108.43}

    item = await add_item(client, trip, owner, place=place)

    assert item["place"]["google_place_id"] == ref_id


async def test_patch_item(client: httpx.AsyncClient, trip: dict, owner: User) -> None:
    item = await add_item(client, trip, owner)

    response = await client.patch(
        f"{TRIPS}/{trip['id']}/items/{item['id']}",
        json={"version": 1, "title": "Ăn sáng phở", "end_time": None, "day": "2027-01-02"},
        headers=auth_for(owner),
    )

    assert response.status_code == 200, response.text
    body = response.json()
    assert body["title"] == "Ăn sáng phở"
    assert body["end_time"] is None
    assert body["day"] == "2027-01-02"
    assert body["start_time"] == "08:00"
    assert body["version"] == 2


async def test_patch_item_checks_merged_times(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    item = await add_item(client, trip, owner)  # 08:00 - 09:30

    response = await client.patch(
        f"{TRIPS}/{trip['id']}/items/{item['id']}",
        json={"version": 1, "start_time": "10:00"},
        headers=auth_for(owner),
    )

    assert response.status_code == 422


async def test_item_version_conflict_returns_current(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    item = await add_item(client, trip, owner)
    url = f"{TRIPS}/{trip['id']}/items/{item['id']}"

    await client.patch(url, json={"version": 1, "title": "Mới"}, headers=auth_for(owner))
    stale = await client.patch(url, json={"version": 1, "title": "Cũ"}, headers=auth_for(owner))

    assert stale.status_code == 409
    error = stale.json()["error"]
    assert error["code"] == "version_conflict"
    assert error["current"]["title"] == "Mới"
    assert error["current"]["version"] == 2


async def test_delete_item(client: httpx.AsyncClient, trip: dict, owner: User) -> None:
    item = await add_item(client, trip, owner)
    url = f"{TRIPS}/{trip['id']}/items/{item['id']}"

    assert (await client.delete(url, headers=auth_for(owner))).status_code == 204
    assert (await client.get(f"{TRIPS}/{trip['id']}/items", headers=auth_for(owner))).json() == []
    again = await client.delete(url, headers=auth_for(owner))
    assert again.status_code == 404
    assert again.json()["error"]["code"] == "item_not_found"


async def test_item_of_another_trip_404(client: httpx.AsyncClient, trip: dict, owner: User) -> None:
    other_trip = await create_trip(client, owner, name="Khác")
    item = await add_item(client, other_trip, owner)

    response = await client.patch(
        f"{TRIPS}/{trip['id']}/items/{item['id']}",
        json={"version": 1, "title": "X"},
        headers=auth_for(owner),
    )

    assert response.status_code == 404
    assert response.json()["error"]["code"] == "item_not_found"


@pytest.mark.parametrize("role", ["viewer", "stranger"])
async def test_viewer_cannot_write_items(
    client: httpx.AsyncClient, trip: dict, owner: User, session: AsyncSession, role: str
) -> None:
    item = await add_item(client, trip, owner)
    caller = await make_user(session)
    if role == "viewer":
        await add_member(session, trip["id"], caller, "viewer")
    expected = 403 if role == "viewer" else 404
    base = f"{TRIPS}/{trip['id']}/items"

    responses = [
        await client.post(base, json=item_body(), headers=auth_for(caller)),
        await client.patch(
            f"{base}/{item['id']}", json={"version": 1, "title": "X"}, headers=auth_for(caller)
        ),
        await client.delete(f"{base}/{item['id']}", headers=auth_for(caller)),
    ]

    assert [r.status_code for r in responses] == [expected] * 3
    read = await client.get(base, headers=auth_for(caller))
    assert read.status_code == (200 if role == "viewer" else 404)


async def test_editor_can_write_items(
    client: httpx.AsyncClient, trip: dict, session: AsyncSession
) -> None:
    editor = await make_user(session, display_name="Biên")
    await add_member(session, trip["id"], editor, "editor")

    item = await add_item(client, trip, editor)

    assert item["created_by_name"] == "Biên"
