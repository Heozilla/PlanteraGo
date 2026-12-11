from collections.abc import AsyncIterator, Callable

import httpx
import pytest
from fastapi import FastAPI
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import User
from app.modules.routes.client import FakeRoutesClient, get_routes_client
from tests.conftest import client_for
from tests.factories import add_member, make_user
from tests.integration.test_itinerary import add_item
from tests.integration.trip_helpers import TRIPS, auth_for, create_trip

DAY = "2027-01-01"


def spot(n: int) -> dict:
    return {
        "google_place_id": f"p{n}",
        "name": f"Điểm {n}",
        "lat": round(11.9 + n / 1000, 6),
        "lng": 108.4,
    }


@pytest.fixture
def routes() -> FakeRoutesClient:
    return FakeRoutesClient()


def make_client(app: FastAPI, routes: FakeRoutesClient) -> httpx.AsyncClient:
    app.dependency_overrides[get_routes_client] = lambda: routes
    return client_for(app)


@pytest.fixture
async def client(app: FastAPI, routes: FakeRoutesClient) -> AsyncIterator[httpx.AsyncClient]:
    async with make_client(app, routes) as c:
        yield c


@pytest.fixture
async def owner(session: AsyncSession) -> User:
    return await make_user(session)


@pytest.fixture
async def trip(client: httpx.AsyncClient, owner: User) -> dict:
    return await create_trip(client, owner)


def route_url(trip: dict, day: str = DAY) -> str:
    return f"{TRIPS}/{trip['id']}/days/{day}/route"


async def get_route(
    client: httpx.AsyncClient, trip: dict, user: User, **params: str
) -> httpx.Response:
    return await client.get(route_url(trip), params=params, headers=auth_for(user))


async def test_route_uses_items_in_time_order_with_coordinates(
    client: httpx.AsyncClient, trip: dict, owner: User, routes: FakeRoutesClient
) -> None:
    late = await add_item(client, trip, owner, start_time="15:00", end_time=None, place=spot(2))
    await add_item(client, trip, owner, start_time="12:00", end_time=None, place=None)
    early = await add_item(client, trip, owner, start_time="08:00", end_time=None, place=spot(1))
    await add_item(client, trip, owner, day="2027-01-02", place=spot(3))

    response = await get_route(client, trip, owner)

    assert response.status_code == 200, response.text
    body = response.json()
    assert routes.calls == [([(11.901, 108.4), (11.902, 108.4)], "TWO_WHEELER")]
    assert body["mode"] == "TWO_WHEELER"
    assert body["distance_m"] > 0
    assert body["duration_s"] > 0
    assert body["polyline"]
    (leg,) = body["legs"]
    assert (leg["from_item_id"], leg["to_item_id"]) == (early["id"], late["id"])
    assert leg["distance_m"] == body["distance_m"]


async def test_route_fewer_than_2_points_returns_empty(
    app_with: Callable[..., FastAPI], routes: FakeRoutesClient, owner: User
) -> None:
    app = app_with(quota_routes_per_day=1)
    async with make_client(app, routes) as client:
        trip = await create_trip(client, owner)
        await add_item(client, trip, owner, place=spot(1))
        responses = [await get_route(client, trip, owner) for _ in range(3)]

    for response in responses:
        assert response.status_code == 200
        assert response.json() == {
            "mode": "TWO_WHEELER",
            "distance_m": 0,
            "duration_s": 0,
            "polyline": None,
            "legs": [],
        }
    assert routes.calls == []


async def test_route_cache_hit_skips_client_and_quota(
    app_with: Callable[..., FastAPI], routes: FakeRoutesClient, owner: User, session: AsyncSession
) -> None:
    app = app_with(quota_routes_per_day=1)
    async with make_client(app, routes) as client:
        trip = await create_trip(client, owner)
        await add_item(client, trip, owner, start_time="08:00", end_time=None, place=spot(1))
        await add_item(client, trip, owner, start_time="09:00", end_time=None, place=spot(2))
        viewer = await make_user(session)
        await add_member(session, trip["id"], viewer, "viewer")

        first = await get_route(client, trip, owner)
        second = await get_route(client, trip, viewer)
        third = await get_route(client, trip, owner)

    assert [r.status_code for r in (first, second, third)] == [200, 200, 200]
    assert second.json() == first.json()
    assert len(routes.calls) == 1


async def test_route_cache_invalidated_by_item_change(
    client: httpx.AsyncClient, trip: dict, owner: User, routes: FakeRoutesClient
) -> None:
    await add_item(client, trip, owner, start_time="08:00", end_time=None, place=spot(1))
    moved = await add_item(client, trip, owner, start_time="09:00", end_time=None, place=spot(2))
    await get_route(client, trip, owner)

    # Renaming does not change the points: still cached.
    await client.patch(
        f"{TRIPS}/{trip['id']}/items/{moved['id']}",
        json={"version": 1, "title": "Đổi tên"},
        headers=auth_for(owner),
    )
    await get_route(client, trip, owner)
    assert len(routes.calls) == 1

    await client.patch(
        f"{TRIPS}/{trip['id']}/items/{moved['id']}",
        json={"version": 2, "place": spot(5)},
        headers=auth_for(owner),
    )
    await get_route(client, trip, owner)
    assert len(routes.calls) == 2
    assert routes.calls[-1][0][-1] == (11.905, 108.4)


async def test_route_cache_is_per_mode(
    client: httpx.AsyncClient, trip: dict, owner: User, routes: FakeRoutesClient
) -> None:
    await add_item(client, trip, owner, start_time="08:00", end_time=None, place=spot(1))
    await add_item(client, trip, owner, start_time="09:00", end_time=None, place=spot(2))

    walk = await get_route(client, trip, owner, mode="WALK")
    drive = await get_route(client, trip, owner, mode="DRIVE")

    assert (walk.json()["mode"], drive.json()["mode"]) == ("WALK", "DRIVE")
    assert [mode for _, mode in routes.calls] == ["WALK", "DRIVE"]


async def test_route_more_than_25_points_400(
    client: httpx.AsyncClient, trip: dict, owner: User, routes: FakeRoutesClient
) -> None:
    for n in range(26):
        await add_item(
            client,
            trip,
            owner,
            start_time=f"{n // 2:02d}:{(n % 2) * 30:02d}",
            end_time=None,
            place=spot(n),
        )

    response = await get_route(client, trip, owner)

    assert response.status_code == 400
    assert response.json()["error"]["code"] == "too_many_points"
    assert routes.calls == []


async def test_route_default_mode_two_wheeler(
    client: httpx.AsyncClient, trip: dict, owner: User, routes: FakeRoutesClient
) -> None:
    await add_item(client, trip, owner, start_time="08:00", end_time=None, place=spot(1))
    await add_item(client, trip, owner, start_time="09:00", end_time=None, place=spot(2))

    await get_route(client, trip, owner)
    bad = await get_route(client, trip, owner, mode="BICYCLE")

    assert routes.calls[0][1] == "TWO_WHEELER"
    assert bad.status_code == 422


async def test_route_quota(
    app_with: Callable[..., FastAPI], routes: FakeRoutesClient, owner: User
) -> None:
    app = app_with(quota_routes_per_day=1)
    async with make_client(app, routes) as client:
        trip = await create_trip(client, owner)
        await add_item(client, trip, owner, start_time="08:00", end_time=None, place=spot(1))
        await add_item(client, trip, owner, start_time="09:00", end_time=None, place=spot(2))
        ok = await get_route(client, trip, owner)
        over = await get_route(client, trip, owner, mode="WALK")

    assert ok.status_code == 200
    assert over.status_code == 429
    assert over.json()["error"]["code"] == "daily_quota_exceeded"


async def test_route_errors(
    client: httpx.AsyncClient,
    trip: dict,
    owner: User,
    routes: FakeRoutesClient,
    session: AsyncSession,
) -> None:
    await add_item(client, trip, owner, start_time="08:00", end_time=None, place=spot(1))
    await add_item(client, trip, owner, start_time="09:00", end_time=None, place=spot(2))

    outside = await client.get(route_url(trip, "2027-02-01"), headers=auth_for(owner))
    assert outside.status_code == 422
    assert outside.json()["error"]["code"] == "day_out_of_range"

    stranger = await make_user(session)
    assert (await get_route(client, trip, stranger)).status_code == 404
    assert (await client.get(route_url(trip))).status_code == 401

    routes.fail = True
    down = await get_route(client, trip, owner)
    assert down.status_code == 502
    assert down.json()["error"]["code"] == "routes_unavailable"

    routes.fail = False
    routes.no_route = True
    none = await get_route(client, trip, owner)
    assert none.status_code == 422
    assert none.json()["error"]["code"] == "no_route"
