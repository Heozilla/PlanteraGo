"""VIETMAP Maps API (maps.vietmap.vn) for place search.

Google Maps Platform cannot be billed to accounts in Vietnam, so production uses VIETMAP.
Autocomplete hits carry a `ref_id` but no coordinates; `details` (Place v4) resolves a ref id to a
place. VIETMAP has no ratings or photos. Each call counts as one transaction.
Docs: https://maps.vietmap.vn/docs/map-api/overview
"""

import logging
from typing import Any

import httpx

from app.modules.places.client import PlaceNotFound, PlacesUnavailable
from app.modules.places.schemas import PlaceOut, PlaceSuggestion

logger = logging.getLogger(__name__)

BASE_URL = "https://maps.vietmap.vn/api"
# display_type 5: `name` and `address` as separate fields (recommended by the docs).
DISPLAY_TYPE = 5


class VietmapPlacesClient:
    def __init__(self, api_key: str, http: httpx.AsyncClient) -> None:
        self._key = api_key
        self._http = http

    async def _get(self, path: str, params: dict[str, Any]) -> Any:
        try:
            response = await self._http.get(
                f"{BASE_URL}/{path}", params={"apikey": self._key, **params}
            )
        except httpx.HTTPError as exc:
            logger.warning("vietmap %s failed: %s", path, type(exc).__name__)
            raise PlacesUnavailable from exc
        if response.status_code == 404:
            raise PlaceNotFound
        if response.status_code >= 400:
            # 401: wrong key; 423: quota used up or API not enabled for the key.
            logger.warning("vietmap %s returned %s", path, response.status_code)
            raise PlacesUnavailable
        try:
            return response.json()
        except ValueError as exc:
            raise PlacesUnavailable from exc

    async def _search(
        self, text: str, lat: float | None, lng: float | None, *, poi_only: bool
    ) -> list[PlaceSuggestion]:
        params: dict[str, Any] = {"text": text, "display_type": DISPLAY_TYPE}
        if lat is not None and lng is not None:
            params["focus"] = f"{lat},{lng}"
        if poi_only:
            params["layers"] = "POI"
        data = await self._get("autocomplete/v4", params)
        if not isinstance(data, list):
            logger.warning("vietmap autocomplete: unexpected body")
            raise PlacesUnavailable
        result = []
        for hit in data:
            ref_id = hit.get("ref_id")
            name = hit.get("name") or hit.get("display")
            if not ref_id or not name:
                continue
            result.append(
                PlaceSuggestion(
                    google_place_id=str(ref_id),
                    main_text=str(name),
                    secondary_text=hit.get("address") or None,
                    types=[str(c) for c in hit.get("categories") or []],
                    distance_km=hit.get("distance"),
                )
            )
        return result

    async def autocomplete(
        self, q: str, lat: float | None, lng: float | None, session_token: str | None
    ) -> list[PlaceSuggestion]:
        return await self._search(q, lat, lng, poi_only=False)

    async def text_search(
        self, q: str, included_type: str | None, lat: float | None, lng: float | None
    ) -> list[PlaceSuggestion]:
        # Categories are searched by their Vietnamese words (the app sends e.g. "quán ăn"),
        # limited to points of interest near the map position.
        return await self._search(q, lat, lng, poi_only=True)

    async def details(self, place_id: str, session_token: str | None) -> PlaceOut:
        data = await self._get("place/v4", {"refid": place_id})
        if not isinstance(data, dict) or data.get("lat") is None or data.get("lng") is None:
            raise PlaceNotFound
        name = data.get("name") or data.get("display")
        if not name:
            raise PlaceNotFound
        return PlaceOut(
            id=None,
            google_place_id=place_id,
            name=str(name),
            address=data.get("address") or data.get("display"),
            lat=float(data["lat"]),
            lng=float(data["lng"]),
            primary_type=None,
        )

    async def photo(self, name: str, max_px: int) -> tuple[bytes, str]:
        raise PlaceNotFound  # VIETMAP has no place photos
