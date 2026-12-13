"""VIETMAP Route v4 (maps.vietmap.vn), used in production because Google Maps Platform cannot be
billed to accounts in Vietnam.

The response follows GraphHopper: `paths[0]` has the total `distance` (m), `time` (ms), the route
as an encoded polyline (precision 5, same format as Google), and `instructions`; an instruction
with `sign == 5` marks reaching an intermediate waypoint, which splits the route into legs. When
the legs cannot be read that way, each leg is routed on its own.

VIETMAP has no walking profile: walking uses the motorbike route's distance at walking speed.
Docs: https://maps.vietmap.vn/docs/map-api/route-version/route-v4/
"""

import logging
from typing import Any

import httpx

from app.modules.routes.client import (
    Leg,
    NoRoute,
    Point,
    Route,
    RoutesUnavailable,
    TravelMode,
    _encode_polyline,
)

logger = logging.getLogger(__name__)

URL = "https://maps.vietmap.vn/api/route/v4"
VEHICLE: dict[str, str] = {"TWO_WHEELER": "motorcycle", "DRIVE": "car", "WALK": "motorcycle"}
WALK_SPEED_M_PER_S = 1.25  # about 4.5 km/h
REACHED_VIA = 5


def decode_polyline(encoded: str) -> list[Point]:
    points: list[Point] = []
    index = lat = lng = 0
    while index < len(encoded):
        for coordinate in range(2):
            shift = result = 0
            while True:
                byte = ord(encoded[index]) - 63
                index += 1
                result |= (byte & 0x1F) << shift
                shift += 5
                if byte < 0x20:
                    break
            delta = ~(result >> 1) if result & 1 else result >> 1
            if coordinate == 0:
                lat += delta
            else:
                lng += delta
        points.append((lat / 1e5, lng / 1e5))
    return points


class VietmapRoutesClient:
    def __init__(self, api_key: str, http: httpx.AsyncClient) -> None:
        self._key = api_key
        self._http = http

    async def _path(self, points: list[Point], mode: TravelMode) -> dict[str, Any]:
        params: list[tuple[str, str]] = [("apikey", self._key), ("vehicle", VEHICLE[mode])]
        params += [("point", f"{lat},{lng}") for lat, lng in points]
        try:
            response = await self._http.get(URL, params=params)
        except httpx.HTTPError as exc:
            logger.warning("vietmap route failed: %s", type(exc).__name__)
            raise RoutesUnavailable from exc
        if response.status_code >= 400:
            # 401: wrong key; 423: quota used up or API not enabled for the key.
            logger.warning("vietmap route returned %s", response.status_code)
            raise RoutesUnavailable
        try:
            data = response.json()
        except ValueError as exc:
            raise RoutesUnavailable from exc
        code = data.get("code")
        paths = data.get("paths") or []
        if code == "ZERO_RESULTS" or (code == "OK" and not paths):
            raise NoRoute
        if code == "MAX_POINTS_EXCEED":
            raise _TooManyPoints
        if code != "OK":
            logger.warning("vietmap route code %s", code)
            raise RoutesUnavailable
        return paths[0]

    @staticmethod
    def _legs_from_instructions(path: dict[str, Any], count: int) -> list[Leg] | None:
        legs: list[Leg] = []
        distance = time_ms = 0.0
        for instruction in path.get("instructions") or []:
            distance += instruction.get("distance") or 0
            time_ms += instruction.get("time") or 0
            if instruction.get("sign") == REACHED_VIA:
                legs.append(Leg(distance_m=round(distance), duration_s=round(time_ms / 1000)))
                distance = time_ms = 0.0
        legs.append(Leg(distance_m=round(distance), duration_s=round(time_ms / 1000)))
        return legs if len(legs) == count else None

    async def compute(self, points: list[Point], mode: TravelMode) -> Route:
        try:
            path = await self._path(points, mode)
            legs = self._legs_from_instructions(path, len(points) - 1)
            polyline = str(path.get("points") or "")
        except _TooManyPoints:
            path, legs, polyline = None, None, ""
        if path is None or legs is None:
            # Route each leg alone (one transaction per leg) and join the lines.
            legs, line = [], []
            for a, b in zip(points, points[1:], strict=False):
                leg_path = await self._path([a, b], mode)
                legs.append(
                    Leg(
                        distance_m=round(leg_path.get("distance") or 0),
                        duration_s=round((leg_path.get("time") or 0) / 1000),
                    )
                )
                leg_line = decode_polyline(str(leg_path.get("points") or ""))
                line += leg_line[1:] if line else leg_line
            polyline = _encode_polyline(line)
        if mode == "WALK":
            legs = [
                Leg(
                    distance_m=leg.distance_m, duration_s=round(leg.distance_m / WALK_SPEED_M_PER_S)
                )
                for leg in legs
            ]
        return Route(
            distance_m=sum(leg.distance_m for leg in legs),
            duration_s=sum(leg.duration_s for leg in legs),
            polyline=polyline,
            legs=legs,
        )


class _TooManyPoints(Exception):
    """The plan allows fewer waypoints per request than this route has."""
