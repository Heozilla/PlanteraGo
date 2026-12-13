import json

import httpx
import pytest

from app.core.config import ConfigError
from app.modules.places.client import (
    FIELD_MASK_DETAILS,
    FIELD_MASK_SEARCH,
    FakePlacesClient,
    GooglePlacesClient,
    PlaceNotFound,
    PlacesUnavailable,
    build_places_client,
)
from tests.conftest import make_settings

KEY = "server-key-123"

PLACE_JSON = {
    "id": "ChIJ-cho",
    "displayName": {"text": "Chợ Đà Lạt", "languageCode": "vi"},
    "formattedAddress": "Nguyễn Thị Minh Khai, Đà Lạt",
    "location": {"latitude": 11.9429, "longitude": 108.4372},
    "primaryType": "market",
    "rating": 4.3,
    "userRatingCount": 25410,
    "photos": [{"name": "places/ChIJ-cho/photos/p1"}, {"name": "places/ChIJ-cho/photos/p2"}],
}


def client_with(handler: object) -> tuple[GooglePlacesClient, list[httpx.Request]]:
    seen: list[httpx.Request] = []

    def record(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        return handler(request)  # type: ignore[operator]

    http = httpx.AsyncClient(transport=httpx.MockTransport(record))
    return GooglePlacesClient(KEY, http), seen


async def test_text_search_sends_field_mask_and_region() -> None:
    client, seen = client_with(lambda r: httpx.Response(200, json={"places": [PLACE_JSON]}))

    places = await client.text_search("chợ", "tourist_attraction", 11.94, 108.43)

    request = seen[0]
    assert request.method == "POST"
    assert str(request.url) == "https://places.googleapis.com/v1/places:searchText"
    assert request.headers["X-Goog-Api-Key"] == KEY
    assert request.headers["X-Goog-FieldMask"] == FIELD_MASK_SEARCH
    body = json.loads(request.content)
    assert body["textQuery"] == "chợ"
    assert body["regionCode"] == "VN"
    assert body["languageCode"] == "vi"
    assert body["includedType"] == "tourist_attraction"
    circle = body["locationBias"]["circle"]
    assert circle["center"] == {"latitude": 11.94, "longitude": 108.43}
    assert circle["radius"] == 30000.0

    # Text search returns suggestions; coordinates come from details().
    (place,) = places
    assert place.google_place_id == "ChIJ-cho"
    assert place.main_text == "Chợ Đà Lạt"
    assert place.secondary_text == "Nguyễn Thị Minh Khai, Đà Lạt"
    assert place.types == ["market"]
    assert place.rating == 4.3
    assert place.rating_count == 25410


def test_field_masks() -> None:
    assert FIELD_MASK_SEARCH == (
        "places.id,places.displayName,places.formattedAddress,places.location,"
        "places.primaryType,places.rating,places.userRatingCount,places.photos"
    )
    assert FIELD_MASK_DETAILS == (
        "id,displayName,formattedAddress,location,primaryType,rating,userRatingCount,photos"
    )


async def test_text_search_without_location_or_type() -> None:
    client, seen = client_with(lambda r: httpx.Response(200, json={}))

    assert await client.text_search("phở", None, None, None) == []

    body = json.loads(seen[0].content)
    assert "locationBias" not in body
    assert "includedType" not in body


async def test_search_skips_places_without_location() -> None:
    broken = {"id": "x", "displayName": {"text": "Không có toạ độ"}}
    client, _ = client_with(lambda r: httpx.Response(200, json={"places": [broken, PLACE_JSON]}))

    places = await client.text_search("chợ", None, None, None)

    assert [p.google_place_id for p in places] == ["ChIJ-cho"]


async def test_autocomplete() -> None:
    response = {
        "suggestions": [
            {
                "placePrediction": {
                    "placeId": "ChIJ-cho",
                    "text": {"text": "Chợ Đà Lạt, Đà Lạt, Lâm Đồng"},
                    "structuredFormat": {
                        "mainText": {"text": "Chợ Đà Lạt"},
                        "secondaryText": {"text": "Đà Lạt, Lâm Đồng"},
                    },
                    "types": ["market", "point_of_interest"],
                }
            },
            {"queryPrediction": {"text": {"text": "chợ đêm"}}},
        ]
    }
    client, seen = client_with(lambda r: httpx.Response(200, json=response))

    suggestions = await client.autocomplete("chợ đà", 11.94, 108.43, "sess-1")

    body = json.loads(seen[0].content)
    assert str(seen[0].url) == "https://places.googleapis.com/v1/places:autocomplete"
    assert body["input"] == "chợ đà"
    assert body["sessionToken"] == "sess-1"
    assert body["includedRegionCodes"] == ["vn"]
    assert body["languageCode"] == "vi"
    assert body["regionCode"] == "VN"
    assert body["locationBias"]["circle"]["radius"] == 30000.0
    assert [s.model_dump() for s in suggestions] == [
        {
            "google_place_id": "ChIJ-cho",
            "main_text": "Chợ Đà Lạt",
            "secondary_text": "Đà Lạt, Lâm Đồng",
            "types": ["market", "point_of_interest"],
            "rating": None,
            "rating_count": None,
            "distance_km": None,
        }
    ]


async def test_details_uses_unprefixed_mask_and_session() -> None:
    client, seen = client_with(lambda r: httpx.Response(200, json=PLACE_JSON))

    place = await client.details("ChIJ-cho", "sess-1")

    request = seen[0]
    assert request.method == "GET"
    assert request.url.path == "/v1/places/ChIJ-cho"
    assert request.url.params["languageCode"] == "vi"
    assert request.url.params["regionCode"] == "VN"
    assert request.url.params["sessionToken"] == "sess-1"
    assert request.headers["X-Goog-FieldMask"] == FIELD_MASK_DETAILS
    assert place.name == "Chợ Đà Lạt"


async def test_details_not_found() -> None:
    client, _ = client_with(lambda r: httpx.Response(404, json={"error": {"code": 404}}))

    with pytest.raises(PlaceNotFound):
        await client.details("ChIJ-missing", None)


@pytest.mark.parametrize("status", [400, 403, 429, 500, 503])
async def test_upstream_errors_become_unavailable(status: int) -> None:
    client, _ = client_with(lambda r: httpx.Response(status, json={}))

    with pytest.raises(PlacesUnavailable):
        await client.text_search("chợ", None, None, None)


async def test_network_error_becomes_unavailable() -> None:
    def fail(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectTimeout("timeout", request=request)

    client, _ = client_with(fail)

    with pytest.raises(PlacesUnavailable):
        await client.text_search("chợ", None, None, None)


async def test_photo_follows_redirect_with_key_in_header_only() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.host == "places.googleapis.com":
            return httpx.Response(302, headers={"Location": "https://lh3.example.com/img"})
        return httpx.Response(200, content=b"JPEG", headers={"Content-Type": "image/jpeg"})

    client, seen = client_with(handler)

    data, content_type = await client.photo("places/ChIJ-cho/photos/p1", 400)

    assert (data, content_type) == (b"JPEG", "image/jpeg")
    first = seen[0]
    assert first.url.path == "/v1/places/ChIJ-cho/photos/p1/media"
    assert first.url.params["maxWidthPx"] == "400"
    assert "key" not in first.url.params
    assert first.headers["X-Goog-Api-Key"] == KEY
    # The key is never sent to the image host.
    assert "X-Goog-Api-Key" not in seen[1].headers


def test_build_places_client() -> None:
    assert isinstance(build_places_client(make_settings()), FakePlacesClient)
    google = build_places_client(make_settings(places_provider="google", google_server_key="k"))
    assert isinstance(google, GooglePlacesClient)
    with pytest.raises(ConfigError, match="GOOGLE_SERVER_KEY"):
        make_settings(places_provider="google")
