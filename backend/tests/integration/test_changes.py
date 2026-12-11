from datetime import UTC, datetime, timedelta

import httpx
import pytest
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import User
from tests.factories import make_user
from tests.integration.test_itinerary import add_item
from tests.integration.trip_helpers import TRIPS, auth_for, create_trip


@pytest.fixture
async def owner(session: AsyncSession) -> User:
    return await make_user(session)


@pytest.fixture
async def trip(client: httpx.AsyncClient, owner: User) -> dict:
    return await create_trip(client, owner)


async def changes(client: httpx.AsyncClient, trip: dict, user: User, since: str) -> dict:
    response = await client.get(
        f"{TRIPS}/{trip['id']}/changes", params={"since": since}, headers=auth_for(user)
    )
    assert response.status_code == 200, response.text
    return response.json()


async def test_changes_since_returns_updates_and_deletions(
    client: httpx.AsyncClient, trip: dict, owner: User, session: AsyncSession
) -> None:
    kept = await add_item(client, trip, owner, title="Giữ")
    gone = await add_item(client, trip, owner, title="Bỏ")
    t0 = (await changes(client, trip, owner, datetime.now(UTC).isoformat()))["server_time"]

    base = f"{TRIPS}/{trip['id']}/items"
    await client.patch(
        f"{base}/{kept['id']}", json={"version": 1, "title": "Đã sửa"}, headers=auth_for(owner)
    )
    await client.delete(f"{base}/{gone['id']}", headers=auth_for(owner))

    feed = await changes(client, trip, owner, t0)
    assert [i["title"] for i in feed["items"]] == ["Đã sửa"]
    assert feed["deleted_item_ids"] == [gone["id"]]
    assert feed["trip"] is None
    assert feed["members_changed"] is False

    later = await changes(client, trip, owner, feed["server_time"])
    assert later["items"] == []
    assert later["deleted_item_ids"] == []
    assert later["trip"] is None
    assert later["members_changed"] is False


async def test_changes_includes_trip_and_member_changes(
    client: httpx.AsyncClient, trip: dict, owner: User, session: AsyncSession
) -> None:
    t0 = (await changes(client, trip, owner, datetime.now(UTC).isoformat()))["server_time"]

    await client.patch(
        f"{TRIPS}/{trip['id']}", json={"version": 1, "name": "Tên mới"}, headers=auth_for(owner)
    )
    invite = (
        await client.post(
            f"{TRIPS}/{trip['id']}/invites", json={"role": "viewer"}, headers=auth_for(owner)
        )
    ).json()
    guest = await make_user(session)
    await client.post(
        "/api/v1/invites/join", json={"code": invite["room_code"]}, headers=auth_for(guest)
    )

    feed = await changes(client, trip, guest, t0)
    assert feed["trip"]["name"] == "Tên mới"
    assert feed["trip"]["my_role"] == "viewer"
    assert feed["members_changed"] is True


async def test_changes_from_long_ago_returns_everything(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    await add_item(client, trip, owner)
    since = (datetime.now(UTC) - timedelta(days=1)).isoformat()

    feed = await changes(client, trip, owner, since)

    assert len(feed["items"]) == 1
    assert feed["trip"]["id"] == trip["id"]
    assert feed["members_changed"] is True


async def test_changes_needs_timezone_aware_since(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    for since in ("2027-01-01T00:00:00", "yesterday"):
        response = await client.get(
            f"{TRIPS}/{trip['id']}/changes", params={"since": since}, headers=auth_for(owner)
        )
        assert response.status_code == 422


async def test_changes_hidden_from_strangers(
    client: httpx.AsyncClient, trip: dict, session: AsyncSession
) -> None:
    stranger = await make_user(session)

    response = await client.get(
        f"{TRIPS}/{trip['id']}/changes",
        params={"since": datetime.now(UTC).isoformat()},
        headers=auth_for(stranger),
    )

    assert response.status_code == 404


async def test_shrink_dates_requires_confirmation(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    kept = await add_item(client, trip, owner, day="2027-01-02")
    cut = await add_item(client, trip, owner, day="2027-01-03")
    url = f"{TRIPS}/{trip['id']}"

    refused = await client.patch(
        url, json={"version": 1, "end_date": "2027-01-02"}, headers=auth_for(owner)
    )
    assert refused.status_code == 409
    error = refused.json()["error"]
    assert error["code"] == "items_outside_range"
    assert error["count"] == 1

    confirmed = await client.patch(
        url,
        json={"version": 1, "end_date": "2027-01-02", "confirm_delete_items": True},
        headers=auth_for(owner),
    )
    assert confirmed.status_code == 200, confirmed.text
    assert confirmed.json()["end_date"] == "2027-01-02"
    items = (await client.get(f"{url}/items", headers=auth_for(owner))).json()
    assert [i["id"] for i in items] == [kept["id"]]
    assert cut["id"] not in [i["id"] for i in items]


async def test_shrink_start_date_counts_early_items(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    await add_item(client, trip, owner, day="2027-01-01")

    response = await client.patch(
        f"{TRIPS}/{trip['id']}",
        json={"version": 1, "start_date": "2027-01-02"},
        headers=auth_for(owner),
    )

    assert response.status_code == 409
    assert response.json()["error"]["count"] == 1


async def test_moving_dates_without_items_needs_no_confirmation(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    response = await client.patch(
        f"{TRIPS}/{trip['id']}",
        json={"version": 1, "start_date": "2027-02-01", "end_date": "2027-02-02"},
        headers=auth_for(owner),
    )

    assert response.status_code == 200
