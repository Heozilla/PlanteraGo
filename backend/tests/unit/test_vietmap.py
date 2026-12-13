import httpx
import pytest

from app.core.config import ConfigError
from app.modules.places.client import PlaceNotFound, PlacesUnavailable, build_places_client
from app.modules.places.vietmap import VietmapPlacesClient
from app.modules.routes.client import NoRoute, RoutesUnavailable, build_routes_client
from app.modules.routes.vietmap import VietmapRoutesClient, _encode_polyline, decode_polyline
from tests.conftest import make_settings

KEY = "vm-key"
A, B, C = (11.94, 108.43), (11.95, 108.44), (11.96, 108.45)


def http_with(handler: object) -> tuple[httpx.AsyncClient, list[httpx.Request]]:
    seen: list[httpx.Request] = []

    def record(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        return handler(request)  # type: ignore[operator]

    return httpx.AsyncClient(transport=httpx.MockTransport(record)), seen


AUTOCOMPLETE = [
    {
        "ref_id": "auto:abc123",
        "distance": 0.8,
        "address": "Phường 1, Đà Lạt, Lâm Đồng",
        "name": "Chợ Đà Lạt",
        "display": "Chợ Đà Lạt, Phường 1, Đà Lạt, Lâm Đồng",
        "categories": [1001],
    },
    {"ref_id": None, "name": "bỏ qua"},
]


async def test_autocomplete_params_and_mapping() -> None:
    http, seen = http_with(lambda r: httpx.Response(200, json=AUTOCOMPLETE))

    hits = await VietmapPlacesClient(KEY, http).autocomplete("chợ đà", 11.94, 108.43, "tok")

    params = seen[0].url.params
    assert seen[0].url.path == "/api/autocomplete/v4"
    assert params["apikey"] == KEY
    assert params["text"] == "chợ đà"
    assert params["focus"] == "11.94,108.43"
    assert params["display_type"] == "5"
    assert "layers" not in params
    assert [h.model_dump() for h in hits] == [
        {
            "google_place_id": "auto:abc123",
            "main_text": "Chợ Đà Lạt",
            "secondary_text": "Phường 1, Đà Lạt, Lâm Đồng",
            "types": ["1001"],
            "rating": None,
            "rating_count": None,
            "distance_km": 0.8,
        }
    ]


async def test_text_search_limits_to_points_of_interest() -> None:
    http, seen = http_with(lambda r: httpx.Response(200, json=AUTOCOMPLETE))

    hits = await VietmapPlacesClient(KEY, http).text_search("quán ăn", "restaurant", None, None)

    assert seen[0].url.params["layers"] == "POI"
    assert "focus" not in seen[0].url.params
    assert [h.google_place_id for h in hits] == ["auto:abc123"]


async def test_details() -> None:
    body = {
        "display": "Chợ Đà Lạt, Phường 1",
        "name": "Chợ Đà Lạt",
        "address": "Phường 1",
        "lat": 11.9429,
        "lng": 108.4372,
    }
    http, seen = http_with(lambda r: httpx.Response(200, json=body))

    place = await VietmapPlacesClient(KEY, http).details("auto:abc123", None)

    assert seen[0].url.path == "/api/place/v4"
    assert seen[0].url.params["refid"] == "auto:abc123"
    assert (place.google_place_id, place.name, place.address) == (
        "auto:abc123",
        "Chợ Đà Lạt",
        "Phường 1",
    )
    assert (place.lat, place.lng) == (11.9429, 108.4372)


async def test_details_without_coordinates_is_not_found() -> None:
    http, _ = http_with(lambda r: httpx.Response(200, json={"name": "x"}))

    with pytest.raises(PlaceNotFound):
        await VietmapPlacesClient(KEY, http).details("auto:x", None)


@pytest.mark.parametrize(
    ("status", "body"), [(401, {}), (423, {}), (500, {}), (200, {"error": "?"})]
)
async def test_places_errors_become_unavailable(status: int, body: object) -> None:
    http, _ = http_with(lambda r: httpx.Response(status, json=body))

    with pytest.raises(PlacesUnavailable):
        await VietmapPlacesClient(KEY, http).autocomplete("phở", None, None, None)


async def test_photos_not_available() -> None:
    http, _ = http_with(lambda r: httpx.Response(500))

    with pytest.raises(PlaceNotFound):
        await VietmapPlacesClient(KEY, http).photo("places/a/photos/b", 400)


def route_body(
    points: list[tuple[float, float]], instructions: list[dict], code: str = "OK"
) -> dict:
    return {
        "code": code,
        "paths": [
            {
                "distance": sum(i["distance"] for i in instructions),
                "time": sum(i["time"] for i in instructions),
                "points": _encode_polyline(points),
                "instructions": instructions,
            }
        ],
    }


def step(distance: float, time_ms: int, sign: int = 0) -> dict:
    return {"distance": distance, "time": time_ms, "sign": sign, "text": "", "interval": [0, 1]}


async def test_route_splits_legs_at_waypoints() -> None:
    instructions = [step(3000, 360_000), step(0, 0, sign=5), step(1500, 180_000), step(0, 0, 4)]
    http, seen = http_with(lambda r: httpx.Response(200, json=route_body([A, B, C], instructions)))

    route = await VietmapRoutesClient(KEY, http).compute([A, B, C], "TWO_WHEELER")

    request = seen[0]
    assert request.url.path == "/api/route/v4"
    assert request.url.params["apikey"] == KEY
    assert request.url.params["vehicle"] == "motorcycle"
    assert request.url.params.get_list("point") == ["11.94,108.43", "11.95,108.44", "11.96,108.45"]
    assert [(leg.distance_m, leg.duration_s) for leg in route.legs] == [(3000, 360), (1500, 180)]
    assert (route.distance_m, route.duration_s) == (4500, 540)
    assert decode_polyline(route.polyline) == [A, B, C]


async def test_drive_uses_car_and_walk_uses_walking_speed() -> None:
    http, seen = http_with(
        lambda r: httpx.Response(200, json=route_body([A, B], [step(1250, 120_000), step(0, 0, 4)]))
    )
    client = VietmapRoutesClient(KEY, http)

    await client.compute([A, B], "DRIVE")
    walk = await client.compute([A, B], "WALK")

    assert seen[0].url.params["vehicle"] == "car"
    assert seen[1].url.params["vehicle"] == "motorcycle"
    assert (walk.distance_m, walk.duration_s) == (1250, 1000)


async def test_route_falls_back_to_one_call_per_leg() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        points = request.url.params.get_list("point")
        if len(points) == 3:
            # No waypoint marker: legs cannot be told apart.
            return httpx.Response(200, json=route_body([A, B, C], [step(4500, 540_000)]))
        start, end = [tuple(map(float, p.split(","))) for p in points]
        return httpx.Response(200, json=route_body([start, end], [step(1000, 60_000)]))

    http, seen = http_with(handler)

    route = await VietmapRoutesClient(KEY, http).compute([A, B, C], "TWO_WHEELER")

    assert len(seen) == 3
    assert [(leg.distance_m, leg.duration_s) for leg in route.legs] == [(1000, 60), (1000, 60)]
    assert decode_polyline(route.polyline) == [A, B, C]


async def test_too_many_points_routes_each_leg() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        if len(request.url.params.get_list("point")) > 2:
            return httpx.Response(200, json={"code": "MAX_POINTS_EXCEED", "paths": []})
        return httpx.Response(200, json=route_body([A, B], [step(700, 70_000)]))

    http, _ = http_with(handler)

    route = await VietmapRoutesClient(KEY, http).compute([A, B, C], "DRIVE")

    assert len(route.legs) == 2


async def test_route_errors() -> None:
    http, _ = http_with(lambda r: httpx.Response(200, json={"code": "ZERO_RESULTS", "paths": []}))
    with pytest.raises(NoRoute):
        await VietmapRoutesClient(KEY, http).compute([A, B], "DRIVE")

    for response in (
        httpx.Response(423, json={}),
        httpx.Response(200, json={"code": "ERROR_UNKNOWN"}),
    ):
        http, _ = http_with(lambda r, resp=response: resp)
        with pytest.raises(RoutesUnavailable):
            await VietmapRoutesClient(KEY, http).compute([A, B], "DRIVE")


def test_vietmap_providers_need_a_key() -> None:
    settings = make_settings(
        places_provider="vietmap", routes_provider="vietmap", vietmap_api_key="k"
    )
    assert isinstance(build_places_client(settings), VietmapPlacesClient)
    assert isinstance(build_routes_client(settings), VietmapRoutesClient)
    with pytest.raises(ConfigError, match="VIETMAP_API_KEY"):
        make_settings(places_provider="vietmap")
