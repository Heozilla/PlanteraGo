from datetime import date, timedelta

import httpx
import pytest
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import User
from tests.factories import add_member, make_user
from tests.integration.trip_helpers import auth_for, create_trip

VISITED = "/api/v1/me/visited-provinces"


def d(days: int) -> str:
    return (date.today() + timedelta(days=days)).isoformat()


@pytest.fixture
async def user(session: AsyncSession) -> User:
    return await make_user(session)


async def visited(client: httpx.AsyncClient, user: User) -> list[dict]:
    response = await client.get(VISITED, headers=auth_for(user))
    assert response.status_code == 200
    return response.json()


async def test_visited_auto_after_trip_end(client: httpx.AsyncClient, user: User) -> None:
    ended = await create_trip(client, user, province_code="56", start_date=d(-3), end_date=d(-1))
    await create_trip(client, user, province_code="68", start_date=d(-1), end_date=d(1))

    rows = await visited(client, user)

    assert rows == [{"province_code": "56", "source": "trip", "trip_id": ended["id"]}]

    assert (await client.delete(f"{VISITED}/56", headers=auth_for(user))).status_code == 204
    assert await visited(client, user) == []
    assert await visited(client, user) == []


async def test_removed_province_stays_removed_for_every_ended_trip(
    client: httpx.AsyncClient, user: User
) -> None:
    await create_trip(client, user, province_code="56", start_date=d(-30), end_date=d(-28))
    await create_trip(client, user, province_code="56", start_date=d(-3), end_date=d(-1))
    assert [r["province_code"] for r in await visited(client, user)] == ["56"]

    await client.delete(f"{VISITED}/56", headers=auth_for(user))

    assert await visited(client, user) == []
    # Marking it by hand still works.
    await client.put(f"{VISITED}/56", headers=auth_for(user))
    assert await visited(client, user) == [
        {"province_code": "56", "source": "manual", "trip_id": None}
    ]


async def test_manual_province_is_not_overwritten(client: httpx.AsyncClient, user: User) -> None:
    await client.put(f"{VISITED}/56", headers=auth_for(user))
    await create_trip(client, user, province_code="56", start_date=d(-3), end_date=d(-1))

    assert await visited(client, user) == [
        {"province_code": "56", "source": "manual", "trip_id": None}
    ]


async def test_members_get_visited_too_but_not_from_deleted_trips(
    client: httpx.AsyncClient, user: User, session: AsyncSession
) -> None:
    friend = await make_user(session)
    trip = await create_trip(client, user, province_code="79", start_date=d(-3), end_date=d(-1))
    await add_member(session, trip["id"], friend, "viewer")
    deleted = await create_trip(client, user, province_code="01", start_date=d(-3), end_date=d(-1))
    await client.delete(f"/api/v1/trips/{deleted['id']}", headers=auth_for(user))

    assert [r["province_code"] for r in await visited(client, friend)] == ["79"]
    assert [r["province_code"] for r in await visited(client, user)] == ["79"]
