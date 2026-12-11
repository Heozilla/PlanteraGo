import json

import httpx
import pytest

from app.core.config import ConfigError
from app.modules.routes.client import (
    FIELD_MASK,
    FakeRoutesClient,
    GoogleRoutesClient,
    NoRoute,
    RoutesUnavailable,
    build_routes_client,
    parse_duration,
)
from tests.conftest import make_settings

KEY = "server-key-123"
POINTS = [(11.94, 108.43), (11.95, 108.44), (11.96, 108.45)]
ROUTE_JSON = {
    "routes": [
        {
            "distanceMeters": 12400,
            "duration": "2280s",
            "polyline": {"encodedPolyline": "abc~def"},
            "legs": [
                {"distanceMeters": 5000, "duration": "900s"},
                {"distanceMeters": 7400, "duration": "1380s"},
            ],
        }
    ]
}


def client_with(handler: object) -> tuple[GoogleRoutesClient, list[httpx.Request]]:
    seen: list[httpx.Request] = []

    def record(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        return handler(request)  # type: ignore[operator]

    return GoogleRoutesClient(KEY, httpx.AsyncClient(transport=httpx.MockTransport(record))), seen


@pytest.mark.parametrize(("raw", "seconds"), [("1234s", 1234), ("0s", 0), ("12.6s", 13), (None, 0)])
def test_duration_string_parsed(raw: str | None, seconds: int) -> None:
    assert parse_duration(raw) == seconds


async def test_compute_sends_points_mask_and_region() -> None:
    client, seen = client_with(lambda r: httpx.Response(200, json=ROUTE_JSON))

    route = await client.compute(POINTS, "TWO_WHEELER")

    request = seen[0]
    assert str(request.url) == "https://routes.googleapis.com/directions/v2:computeRoutes"
    assert request.headers["X-Goog-Api-Key"] == KEY
    assert request.headers["X-Goog-FieldMask"] == FIELD_MASK
    body = json.loads(request.content)
    assert body["origin"] == {"location": {"latLng": {"latitude": 11.94, "longitude": 108.43}}}
    assert body["destination"] == {"location": {"latLng": {"latitude": 11.96, "longitude": 108.45}}}
    assert body["intermediates"] == [
        {"location": {"latLng": {"latitude": 11.95, "longitude": 108.44}}}
    ]
    assert body["travelMode"] == "TWO_WHEELER"
    assert body["routingPreference"] == "TRAFFIC_UNAWARE"
    assert body["languageCode"] == "vi"
    assert body["regionCode"] == "VN"

    assert route.distance_m == 12400
    assert route.duration_s == 2280
    assert route.polyline == "abc~def"
    assert [(leg.distance_m, leg.duration_s) for leg in route.legs] == [(5000, 900), (7400, 1380)]


def test_field_mask() -> None:
    assert FIELD_MASK == (
        "routes.distanceMeters,routes.duration,routes.polyline.encodedPolyline,"
        "routes.legs.distanceMeters,routes.legs.duration"
    )


async def test_walk_has_no_routing_preference_and_two_points_no_intermediates() -> None:
    client, seen = client_with(lambda r: httpx.Response(200, json=ROUTE_JSON))

    await client.compute(POINTS[:2], "WALK")

    body = json.loads(seen[0].content)
    assert "routingPreference" not in body
    assert "intermediates" not in body
    assert body["travelMode"] == "WALK"


async def test_empty_routes_is_no_route() -> None:
    client, _ = client_with(lambda r: httpx.Response(200, json={}))

    with pytest.raises(NoRoute):
        await client.compute(POINTS, "DRIVE")


@pytest.mark.parametrize("status", [400, 403, 429, 500])
async def test_errors_become_unavailable(status: int) -> None:
    client, _ = client_with(lambda r: httpx.Response(status, json={}))

    with pytest.raises(RoutesUnavailable):
        await client.compute(POINTS, "DRIVE")


async def test_network_error_becomes_unavailable() -> None:
    def fail(request: httpx.Request) -> httpx.Response:
        raise httpx.ReadTimeout("slow", request=request)

    client, _ = client_with(fail)

    with pytest.raises(RoutesUnavailable):
        await client.compute(POINTS, "DRIVE")


async def test_fake_client_returns_one_leg_per_pair() -> None:
    fake = FakeRoutesClient()

    route = await fake.compute(POINTS, "WALK")

    assert len(route.legs) == 2
    assert route.distance_m == sum(leg.distance_m for leg in route.legs) > 0
    assert fake.calls == [(POINTS, "WALK")]


def test_build_routes_client() -> None:
    assert isinstance(build_routes_client(make_settings()), FakeRoutesClient)
    google = build_routes_client(make_settings(routes_provider="google", google_server_key="k"))
    assert isinstance(google, GoogleRoutesClient)
    with pytest.raises(ConfigError, match="GOOGLE_SERVER_KEY"):
        make_settings(routes_provider="google")
