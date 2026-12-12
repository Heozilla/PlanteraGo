from collections.abc import AsyncIterator, Callable

import httpx
import pytest
from fastapi import FastAPI
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import User
from app.modules.places.client import FakePlacesClient, get_places_client
from app.modules.places.schemas import PlaceOut, PlaceSuggestion
from tests.conftest import client_for
from tests.factories import make_user
from tests.integration.trip_helpers import auth_for

PLACES = "/api/v1/places"


def place(pid: str, rating: float | None, count: int | None, **kw: object) -> PlaceOut:
    return PlaceOut(
        id=None,
        google_place_id=pid,
        name=kw.get("name", pid),  # type: ignore[arg-type]
        address="Đà Lạt",
        lat=11.9,
        lng=108.4,
        primary_type="tourist_attraction",
        rating=rating,
        rating_count=count,
        photo_name=f"places/{pid}/photos/p1",
    )


@pytest.fixture
def places() -> FakePlacesClient:
    return FakePlacesClient(
        search_results=[
            place("low", 4.0, 5000),
            place("none", None, None),
            place("top-few", 4.8, 20),
            place("top-many", 4.8, 900),
            place("mid", 4.5, 100),
        ],
        suggestions=[
            PlaceSuggestion(
                google_place_id="ChIJ-cho",
                main_text="Chợ Đà Lạt",
                secondary_text="Lâm Đồng",
                types=["market"],
            )
        ],
        details={"ChIJ-cho": place("ChIJ-cho", 4.3, 25410, name="Chợ Đà Lạt")},
        photos={"places/ChIJ-cho/photos/p1": (b"\xff\xd8fake-jpeg", "image/jpeg")},
    )


def make_client(app: FastAPI, places: FakePlacesClient) -> httpx.AsyncClient:
    app.dependency_overrides[get_places_client] = lambda: places
    return client_for(app)


@pytest.fixture
async def client(app: FastAPI, places: FakePlacesClient) -> AsyncIterator[httpx.AsyncClient]:
    async with make_client(app, places) as c:
        yield c


@pytest.fixture
async def user(session: AsyncSession) -> User:
    return await make_user(session)


async def test_search_sorted_by_rating_then_count(
    client: httpx.AsyncClient, user: User, places: FakePlacesClient
) -> None:
    response = await client.get(
        f"{PLACES}/search",
        params={"q": "tham quan", "type": "tourist_attraction", "lat": 11.94, "lng": 108.43},
        headers=auth_for(user),
    )

    assert response.status_code == 200, response.text
    assert [p["google_place_id"] for p in response.json()] == [
        "top-many",
        "top-few",
        "mid",
        "low",
        "none",
    ]
    first = response.json()[0]
    assert first["rating"] == 4.8
    assert first["rating_count"] == 900
    assert first["photo_name"] == "places/top-many/photos/p1"
    assert places.calls == [("text_search", "tham quan", "tourist_attraction", 11.94, 108.43)]


@pytest.mark.parametrize(
    "params",
    [
        {"q": ""},
        {"q": "x" * 201},
        {"q": "phở", "type": "bar"},
        {"q": "phở", "lat": 11.9},
        {"q": "phở", "lat": 91, "lng": 108},
    ],
)
async def test_search_validation(client: httpx.AsyncClient, user: User, params: dict) -> None:
    response = await client.get(f"{PLACES}/search", params=params, headers=auth_for(user))

    assert response.status_code == 422


async def test_autocomplete(
    client: httpx.AsyncClient, user: User, places: FakePlacesClient
) -> None:
    response = await client.get(
        f"{PLACES}/autocomplete",
        params={"q": "chợ", "session_token": "sess-1"},
        headers=auth_for(user),
    )

    assert response.status_code == 200
    assert response.json() == [
        {
            "google_place_id": "ChIJ-cho",
            "main_text": "Chợ Đà Lạt",
            "secondary_text": "Lâm Đồng",
            "types": ["market"],
        }
    ]
    assert places.calls == [("autocomplete", "chợ", None, None, "sess-1")]


async def test_details(client: httpx.AsyncClient, user: User, places: FakePlacesClient) -> None:
    response = await client.get(
        f"{PLACES}/ChIJ-cho", params={"session_token": "sess-1"}, headers=auth_for(user)
    )

    assert response.status_code == 200
    assert response.json()["name"] == "Chợ Đà Lạt"
    missing = await client.get(f"{PLACES}/ChIJ-missing", headers=auth_for(user))
    assert missing.status_code == 404
    assert missing.json()["error"]["code"] == "place_not_found"


async def test_repeated_search_is_served_from_cache(
    client: httpx.AsyncClient, user: User, places: FakePlacesClient, session: AsyncSession
) -> None:
    other = await make_user(session)
    for who in (user, user, other):
        response = await client.get(
            f"{PLACES}/search", params={"q": "  Phở  "}, headers=auth_for(who)
        )
        assert response.status_code == 200

    assert len(places.calls) == 1


async def test_quota_exceeded_after_limit(
    app_with: Callable[..., FastAPI], places: FakePlacesClient, user: User
) -> None:
    app = app_with(quota_places_per_day=3)
    async with make_client(app, places) as client:
        statuses = []
        for i in range(4):
            response = await client.get(
                f"{PLACES}/search", params={"q": f"quán {i}"}, headers=auth_for(user)
            )
            statuses.append(response.status_code)
        # Cached results do not count against the quota.
        cached = await client.get(
            f"{PLACES}/search", params={"q": "quán 0"}, headers=auth_for(user)
        )

    assert statuses == [200, 200, 200, 429]
    error = response.json()["error"]
    assert error["code"] == "daily_quota_exceeded"
    assert error["message"] == "Hôm nay bạn đã tìm quá nhiều, thử lại ngày mai"
    assert cached.status_code == 200


async def test_quota_is_per_user(
    app_with: Callable[..., FastAPI], places: FakePlacesClient, session: AsyncSession
) -> None:
    app = app_with(quota_places_per_day=1)
    first, second = await make_user(session), await make_user(session)
    async with make_client(app, places) as client:
        a = await client.get(f"{PLACES}/search", params={"q": "a"}, headers=auth_for(first))
        b = await client.get(f"{PLACES}/search", params={"q": "b"}, headers=auth_for(second))

    assert (a.status_code, b.status_code) == (200, 200)


async def test_photo_proxy_does_not_leak_key(client: httpx.AsyncClient, user: User) -> None:
    response = await client.get(
        f"{PLACES}/photo",
        params={"name": "places/ChIJ-cho/photos/p1", "max_px": 400},
        headers=auth_for(user),
    )

    assert response.status_code == 200
    assert response.content == b"\xff\xd8fake-jpeg"
    assert response.headers["content-type"] == "image/jpeg"
    assert "max-age" in response.headers["cache-control"]
    for name, value in response.headers.items():
        assert "key=" not in value.lower(), name


async def test_photo_has_daily_quota_and_cache(
    app_with: Callable[..., FastAPI], places: FakePlacesClient, user: User
) -> None:
    """Each photo is a paid Google call: limited per day, and repeats come from the cache."""
    app = app_with(quota_photos_per_day=2)
    photo = {"name": "places/ChIJ-cho/photos/p1", "max_px": 400}
    async with make_client(app, places) as client:
        first = await client.get(f"{PLACES}/photo", params=photo, headers=auth_for(user))
        again = await client.get(f"{PLACES}/photo", params=photo, headers=auth_for(user))
        bigger = await client.get(
            f"{PLACES}/photo", params={**photo, "max_px": 800}, headers=auth_for(user)
        )
        over = await client.get(
            f"{PLACES}/photo", params={**photo, "max_px": 1200}, headers=auth_for(user)
        )

    assert [first.status_code, again.status_code, bigger.status_code] == [200, 200, 200]
    assert again.content == first.content
    assert over.status_code == 429
    assert over.json()["error"]["code"] == "daily_quota_exceeded"


@pytest.mark.parametrize(
    "name", ["https://evil.example/x", "places/a/photos/../../x", "places/a", "places/a/photos/"]
)
async def test_photo_rejects_bad_names(client: httpx.AsyncClient, user: User, name: str) -> None:
    response = await client.get(f"{PLACES}/photo", params={"name": name}, headers=auth_for(user))

    assert response.status_code == 422


async def test_upstream_failure_is_502(
    client: httpx.AsyncClient, user: User, places: FakePlacesClient
) -> None:
    places.fail = True

    response = await client.get(f"{PLACES}/search", params={"q": "phở"}, headers=auth_for(user))

    assert response.status_code == 502
    assert response.json()["error"]["code"] == "places_unavailable"


@pytest.mark.parametrize(
    "path", ["/search?q=a", "/autocomplete?q=a", "/ChIJ-cho", "/photo?name=places/a/photos/b"]
)
async def test_places_requires_auth(client: httpx.AsyncClient, path: str) -> None:
    assert (await client.get(PLACES + path)).status_code == 401
