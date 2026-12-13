"""Google Routes API (computeRoutes) behind a small port, plus a fake for dev and tests."""

import logging
import math
from typing import Annotated, Any, Literal, Protocol

import httpx
from fastapi import Depends, Request
from pydantic import BaseModel

from app.core.config import Settings

logger = logging.getLogger(__name__)

URL = "https://routes.googleapis.com/directions/v2:computeRoutes"
FIELD_MASK = (
    "routes.distanceMeters,routes.duration,routes.polyline.encodedPolyline,"
    "routes.legs.distanceMeters,routes.legs.duration"
)
TravelMode = Literal["TWO_WHEELER", "DRIVE", "WALK"]
Point = tuple[float, float]


class Leg(BaseModel):
    distance_m: int
    duration_s: int


class Route(BaseModel):
    """One computed route; `legs[i]` goes from point i to point i+1."""

    distance_m: int
    duration_s: int
    polyline: str
    legs: list[Leg]


class RoutesUnavailable(Exception):
    pass


class NoRoute(Exception):
    """Google found no way between the points with this travel mode."""


class RoutesClient(Protocol):
    async def compute(self, points: list[Point], mode: TravelMode) -> Route: ...


def parse_duration(raw: str | None) -> int:
    """Google durations look like "1234s" (possibly fractional)."""
    if not raw:
        return 0
    return round(float(raw.rstrip("s")))


def _waypoint(point: Point) -> dict[str, Any]:
    return {"location": {"latLng": {"latitude": point[0], "longitude": point[1]}}}


class GoogleRoutesClient:
    def __init__(self, api_key: str, http: httpx.AsyncClient) -> None:
        self._key = api_key
        self._http = http

    async def compute(self, points: list[Point], mode: TravelMode) -> Route:
        body: dict[str, Any] = {
            "origin": _waypoint(points[0]),
            "destination": _waypoint(points[-1]),
            "travelMode": mode,
            "languageCode": "vi",
            "regionCode": "VN",
            "units": "METRIC",
        }
        if len(points) > 2:
            body["intermediates"] = [_waypoint(p) for p in points[1:-1]]
        if mode in ("DRIVE", "TWO_WHEELER"):
            body["routingPreference"] = "TRAFFIC_UNAWARE"
        headers = {"X-Goog-Api-Key": self._key, "X-Goog-FieldMask": FIELD_MASK}
        try:
            response = await self._http.post(URL, json=body, headers=headers)
        except httpx.HTTPError as exc:
            logger.warning("computeRoutes failed: %s", type(exc).__name__)
            raise RoutesUnavailable from exc
        if response.status_code >= 400:
            logger.warning("computeRoutes returned %s", response.status_code)
            raise RoutesUnavailable
        routes = response.json().get("routes") or []
        if not routes:
            raise NoRoute
        route = routes[0]
        return Route(
            distance_m=route.get("distanceMeters", 0),
            duration_s=parse_duration(route.get("duration")),
            polyline=(route.get("polyline") or {}).get("encodedPolyline", ""),
            legs=[
                Leg(
                    distance_m=leg.get("distanceMeters", 0),
                    duration_s=parse_duration(leg.get("duration")),
                )
                for leg in route.get("legs") or []
            ],
        )


_SPEED_M_PER_S: dict[str, float] = {"TWO_WHEELER": 8.3, "DRIVE": 9.7, "WALK": 1.3}


def _haversine_m(a: Point, b: Point) -> float:
    lat1, lng1, lat2, lng2 = map(math.radians, (*a, *b))
    h = (
        math.sin((lat2 - lat1) / 2) ** 2
        + math.cos(lat1) * math.cos(lat2) * math.sin((lng2 - lng1) / 2) ** 2
    )
    return 2 * 6_371_000 * math.asin(math.sqrt(h))


def _encode_polyline(points: list[Point]) -> str:
    """Google's encoded polyline format, so the fake's output draws on a real map."""
    out: list[str] = []
    prev = (0, 0)
    for lat, lng in points:
        cur = (round(lat * 1e5), round(lng * 1e5))
        for value in (cur[0] - prev[0], cur[1] - prev[1]):
            value = ~(value << 1) if value < 0 else value << 1
            while value >= 0x20:
                out.append(chr((0x20 | (value & 0x1F)) + 63))
                value >>= 5
            out.append(chr(value + 63))
        prev = cur
    return "".join(out)


class FakeRoutesClient:
    """Straight lines at a typical speed; records calls. `fail` / `no_route` simulate errors."""

    def __init__(self) -> None:
        self.calls: list[tuple[list[Point], str]] = []
        self.fail = False
        self.no_route = False

    async def compute(self, points: list[Point], mode: TravelMode) -> Route:
        self.calls.append((list(points), mode))
        if self.fail:
            raise RoutesUnavailable
        if self.no_route:
            raise NoRoute
        legs = []
        for a, b in zip(points, points[1:], strict=False):
            meters = round(_haversine_m(a, b) * 1.3)  # roads are not straight
            legs.append(Leg(distance_m=meters, duration_s=round(meters / _SPEED_M_PER_S[mode])))
        return Route(
            distance_m=sum(leg.distance_m for leg in legs),
            duration_s=sum(leg.duration_s for leg in legs),
            polyline=_encode_polyline(points),
            legs=legs,
        )


def build_routes_client(settings: Settings) -> RoutesClient:
    if settings.routes_provider == "vietmap" and settings.vietmap_api_key is not None:
        from app.modules.routes.vietmap import VietmapRoutesClient

        http = httpx.AsyncClient(timeout=httpx.Timeout(15.0))
        return VietmapRoutesClient(settings.vietmap_api_key.get_secret_value(), http)
    if settings.routes_provider == "google" and settings.google_server_key is not None:
        http = httpx.AsyncClient(timeout=httpx.Timeout(15.0))
        return GoogleRoutesClient(settings.google_server_key.get_secret_value(), http)
    return FakeRoutesClient()


def get_routes_client(request: Request) -> RoutesClient:
    """One client per app, built on first use. Overridden in tests."""
    state = request.app.state
    client = getattr(state, "routes_client", None)
    if client is None:
        client = state.routes_client = build_routes_client(state.settings)
    return client


RoutesDep = Annotated[RoutesClient, Depends(get_routes_client)]
