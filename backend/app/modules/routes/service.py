"""Day routes: the trip's items of one day with coordinates, in time order, through Routes API.

Results are cached for 24 hours in `route_cache`, keyed by a hash of the travel mode and the
rounded coordinates, so an unchanged day never calls Google twice. Cache hits use no quota.
"""

import hashlib
import uuid
from datetime import UTC, date, datetime, timedelta

from pydantic import BaseModel
from sqlalchemy import delete, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.deps import TripAccess
from app.core.errors import AppError
from app.core.quota import consume_quota
from app.models import ItineraryItem, Place, RouteCache, User
from app.modules.routes.client import (
    NoRoute,
    Point,
    Route,
    RoutesClient,
    RoutesUnavailable,
    TravelMode,
)
from app.modules.trips.service import today

MAX_POINTS = 25
CACHE_HOURS = 24


class LegOut(BaseModel):
    from_item_id: uuid.UUID
    to_item_id: uuid.UUID
    distance_m: int
    duration_s: int


class DayRouteOut(BaseModel):
    mode: str
    distance_m: int
    duration_s: int
    polyline: str | None
    legs: list[LegOut]


def cache_key(mode: str, points: list[Point]) -> str:
    raw = mode + "|" + ";".join(f"{lat:.6f},{lng:.6f}" for lat, lng in points)
    return hashlib.sha256(raw.encode()).hexdigest()


async def _day_points(
    session: AsyncSession, trip_id: uuid.UUID, day: date
) -> list[tuple[uuid.UUID, Point]]:
    rows = await session.execute(
        select(ItineraryItem.id, Place.lat, Place.lng)
        .join(Place, Place.id == ItineraryItem.place_id)
        .where(
            ItineraryItem.trip_id == trip_id,
            ItineraryItem.day == day,
            ItineraryItem.deleted_at.is_(None),
        )
        .order_by(ItineraryItem.start_time, ItineraryItem.created_at, ItineraryItem.id)
    )
    return [(item_id, (lat, lng)) for item_id, lat, lng in rows]


async def _cached(session: AsyncSession, key: str) -> Route | None:
    payload = await session.scalar(
        select(RouteCache.payload).where(
            RouteCache.key == key, RouteCache.expires_at > datetime.now(UTC)
        )
    )
    return Route.model_validate(payload) if payload is not None else None


async def _store(session: AsyncSession, key: str, route: Route) -> None:
    now = datetime.now(UTC)
    await session.execute(delete(RouteCache).where(RouteCache.expires_at <= now))
    expires = now + timedelta(hours=CACHE_HOURS)
    await session.execute(
        insert(RouteCache)
        .values(key=key, payload=route.model_dump(), expires_at=expires)
        .on_conflict_do_update(
            index_elements=[RouteCache.key],
            set_={"payload": route.model_dump(), "expires_at": expires},
        )
    )
    await session.commit()


async def day_route(
    session: AsyncSession,
    settings: Settings,
    client: RoutesClient,
    access: TripAccess,
    user: User,
    day: date,
    mode: TravelMode,
) -> DayRouteOut:
    trip = access.trip
    if not (trip.start_date <= day <= trip.end_date):
        raise AppError("day_out_of_range", "Ngày này không nằm trong chuyến đi", 422)
    stops = await _day_points(session, trip.id, day)
    if len(stops) < 2:
        return DayRouteOut(mode=mode, distance_m=0, duration_s=0, polyline=None, legs=[])
    if len(stops) > MAX_POINTS:
        raise AppError(
            "too_many_points",
            f"Mỗi ngày chỉ tính được tuyến đường qua tối đa {MAX_POINTS} điểm",
            400,
        )
    points = [point for _, point in stops]
    key = cache_key(mode, points)
    route = await _cached(session, key)
    if route is None:
        await consume_quota(
            session, user.id, "routes", settings.quota_routes_per_day, today(settings)
        )
        try:
            route = await client.compute(points, mode)
        except RoutesUnavailable:
            raise AppError(
                "routes_unavailable",
                "Không tính được tuyến đường lúc này, vui lòng thử lại sau",
                502,
            ) from None
        except NoRoute:
            raise AppError(
                "no_route", "Không tìm được đường đi giữa các điểm với phương tiện này", 422
            ) from None
        await _store(session, key, route)
    legs = [
        LegOut(
            from_item_id=stops[i][0],
            to_item_id=stops[i + 1][0],
            distance_m=leg.distance_m,
            duration_s=leg.duration_s,
        )
        for i, leg in enumerate(route.legs[: len(stops) - 1])
    ]
    return DayRouteOut(
        mode=mode,
        distance_m=route.distance_m,
        duration_s=route.duration_s,
        polyline=route.polyline,
        legs=legs,
    )
