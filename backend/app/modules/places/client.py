"""Google Places API (New) behind a small port, plus an in-memory fake for dev and tests.

Only the fields in the field masks are requested, which keeps calls in the cheaper SKUs. The
server key travels in a header and never reaches the app.
"""

import logging
from collections.abc import Sequence
from typing import Annotated, Any, Protocol

import httpx
from fastapi import Depends, Request

from app.core.config import Settings
from app.modules.places.schemas import PlaceOut, PlaceSuggestion

logger = logging.getLogger(__name__)

BASE_URL = "https://places.googleapis.com/v1"
_FIELDS = (
    "id",
    "displayName",
    "formattedAddress",
    "location",
    "primaryType",
    "rating",
    "userRatingCount",
    "photos",
)
FIELD_MASK_SEARCH = ",".join(f"places.{f}" for f in _FIELDS)
FIELD_MASK_DETAILS = ",".join(_FIELDS)
FIELD_MASK_AUTOCOMPLETE = (
    "suggestions.placePrediction.placeId,"
    "suggestions.placePrediction.structuredFormat,"
    "suggestions.placePrediction.types"
)
BIAS_RADIUS_M = 30_000.0
LANGUAGE = "vi"
REGION = "VN"


class PlacesUnavailable(Exception):
    """Google did not answer usefully (network error, quota, outage)."""


class PlaceNotFound(Exception):
    pass


class PlacesClient(Protocol):
    async def autocomplete(
        self, q: str, lat: float | None, lng: float | None, session_token: str | None
    ) -> list[PlaceSuggestion]: ...

    async def text_search(
        self, q: str, included_type: str | None, lat: float | None, lng: float | None
    ) -> list[PlaceSuggestion]: ...

    async def details(self, place_id: str, session_token: str | None) -> PlaceOut: ...

    async def photo(self, name: str, max_px: int) -> tuple[bytes, str]: ...


def _bias(lat: float | None, lng: float | None) -> dict[str, Any]:
    if lat is None or lng is None:
        return {}
    return {
        "locationBias": {
            "circle": {"center": {"latitude": lat, "longitude": lng}, "radius": BIAS_RADIUS_M}
        }
    }


def _to_place(data: dict[str, Any]) -> PlaceOut | None:
    location = data.get("location") or {}
    if "latitude" not in location or "longitude" not in location or not data.get("id"):
        return None
    photos = data.get("photos") or []
    return PlaceOut(
        id=None,
        google_place_id=data["id"],
        name=(data.get("displayName") or {}).get("text") or "",
        address=data.get("formattedAddress"),
        lat=location["latitude"],
        lng=location["longitude"],
        primary_type=data.get("primaryType"),
        rating=data.get("rating"),
        rating_count=data.get("userRatingCount"),
        photo_name=photos[0].get("name") if photos else None,
    )


class GooglePlacesClient:
    def __init__(self, api_key: str, http: httpx.AsyncClient) -> None:
        self._key = api_key
        self._http = http

    async def _call(
        self, method: str, path: str, mask: str | None, **kwargs: Any
    ) -> httpx.Response:
        headers = {"X-Goog-Api-Key": self._key}
        if mask:
            headers["X-Goog-FieldMask"] = mask
        try:
            response = await self._http.request(
                method, f"{BASE_URL}/{path}", headers=headers, **kwargs
            )
        except httpx.HTTPError as exc:
            logger.warning("places %s failed: %s", path, type(exc).__name__)
            raise PlacesUnavailable from exc
        if response.status_code == 404:
            raise PlaceNotFound
        if response.status_code >= 400:
            logger.warning("places %s returned %s", path, response.status_code)
            raise PlacesUnavailable
        return response

    async def autocomplete(
        self, q: str, lat: float | None, lng: float | None, session_token: str | None
    ) -> list[PlaceSuggestion]:
        body: dict[str, Any] = {
            "input": q,
            "languageCode": LANGUAGE,
            "regionCode": REGION,
            "includedRegionCodes": ["vn"],
            **_bias(lat, lng),
        }
        if session_token:
            body["sessionToken"] = session_token
        data = (
            await self._call("POST", "places:autocomplete", FIELD_MASK_AUTOCOMPLETE, json=body)
        ).json()
        result = []
        for suggestion in data.get("suggestions") or []:
            prediction = suggestion.get("placePrediction")
            if not prediction or not prediction.get("placeId"):
                continue
            fmt = prediction.get("structuredFormat") or {}
            main = (fmt.get("mainText") or {}).get("text") or (prediction.get("text") or {}).get(
                "text", ""
            )
            result.append(
                PlaceSuggestion(
                    google_place_id=prediction["placeId"],
                    main_text=main,
                    secondary_text=(fmt.get("secondaryText") or {}).get("text"),
                    types=list(prediction.get("types") or []),
                )
            )
        return result

    async def text_search(
        self, q: str, included_type: str | None, lat: float | None, lng: float | None
    ) -> list[PlaceSuggestion]:
        body: dict[str, Any] = {
            "textQuery": q,
            "languageCode": LANGUAGE,
            "regionCode": REGION,
            "pageSize": 20,
            **_bias(lat, lng),
        }
        if included_type:
            body["includedType"] = included_type
        data = (await self._call("POST", "places:searchText", FIELD_MASK_SEARCH, json=body)).json()
        places = [p for p in map(_to_place, data.get("places") or []) if p is not None]
        return [
            PlaceSuggestion(
                google_place_id=p.google_place_id or "",
                main_text=p.name,
                secondary_text=p.address,
                types=[p.primary_type] if p.primary_type else [],
                rating=p.rating,
                rating_count=p.rating_count,
            )
            for p in places
        ]

    async def details(self, place_id: str, session_token: str | None) -> PlaceOut:
        params = {"languageCode": LANGUAGE, "regionCode": REGION}
        if session_token:
            params["sessionToken"] = session_token
        data = (
            await self._call("GET", f"places/{place_id}", FIELD_MASK_DETAILS, params=params)
        ).json()
        place = _to_place(data)
        if place is None:
            raise PlaceNotFound
        return place

    async def photo(self, name: str, max_px: int) -> tuple[bytes, str]:
        response = await self._call(
            "GET", f"{name}/media", None, params={"maxWidthPx": max_px, "maxHeightPx": max_px}
        )
        # Follow the redirect ourselves without the key header, so the key never leaves Google.
        if response.is_redirect:
            location = response.headers.get("Location")
            if not location:
                raise PlacesUnavailable
            try:
                response = await self._http.get(location)
            except httpx.HTTPError as exc:
                raise PlacesUnavailable from exc
            if response.status_code >= 400:
                raise PlacesUnavailable
        return response.content, response.headers.get("Content-Type", "image/jpeg")


class FakePlacesClient:
    """Canned answers for dev and tests; records calls. Set `fail` to simulate an outage."""

    def __init__(
        self,
        *,
        search_results: Sequence[PlaceSuggestion] = (),
        suggestions: Sequence[PlaceSuggestion] = (),
        details: dict[str, PlaceOut] | None = None,
        photos: dict[str, tuple[bytes, str]] | None = None,
    ) -> None:
        self.search_results = list(search_results)
        self.suggestions = list(suggestions)
        self.details_by_id = details or {}
        self.photos = photos or {}
        self.calls: list[tuple[Any, ...]] = []
        self.fail = False

    def _check(self) -> None:
        if self.fail:
            raise PlacesUnavailable

    async def autocomplete(
        self, q: str, lat: float | None, lng: float | None, session_token: str | None
    ) -> list[PlaceSuggestion]:
        self.calls.append(("autocomplete", q, lat, lng, session_token))
        self._check()
        return list(self.suggestions)

    async def text_search(
        self, q: str, included_type: str | None, lat: float | None, lng: float | None
    ) -> list[PlaceSuggestion]:
        self.calls.append(("text_search", q, included_type, lat, lng))
        self._check()
        return list(self.search_results)

    async def details(self, place_id: str, session_token: str | None) -> PlaceOut:
        self.calls.append(("details", place_id, session_token))
        self._check()
        try:
            return self.details_by_id[place_id]
        except KeyError:
            raise PlaceNotFound from None

    async def photo(self, name: str, max_px: int) -> tuple[bytes, str]:
        self.calls.append(("photo", name, max_px))
        self._check()
        try:
            return self.photos[name]
        except KeyError:
            raise PlaceNotFound from None


def build_places_client(settings: Settings) -> PlacesClient:
    if settings.places_provider == "vietmap" and settings.vietmap_api_key is not None:
        from app.modules.places.vietmap import VietmapPlacesClient

        http = httpx.AsyncClient(timeout=httpx.Timeout(10.0))
        return VietmapPlacesClient(settings.vietmap_api_key.get_secret_value(), http)
    if settings.places_provider == "google" and settings.google_server_key is not None:
        http = httpx.AsyncClient(timeout=httpx.Timeout(10.0), follow_redirects=False)
        return GooglePlacesClient(settings.google_server_key.get_secret_value(), http)
    return FakePlacesClient()


def get_places_client(request: Request) -> PlacesClient:
    """One client per app, built on first use. Overridden in tests."""
    state = request.app.state
    client = getattr(state, "places_client", None)
    if client is None:
        client = state.places_client = build_places_client(state.settings)
    return client


Places = Annotated[PlacesClient, Depends(get_places_client)]
