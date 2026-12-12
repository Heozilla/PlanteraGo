import re
from typing import Annotated, Literal

from fastapi import APIRouter, Query, Request, Response

from app.core import rate_limit
from app.core.db import DbSession
from app.core.deps import CurrentUser
from app.core.errors import AppError
from app.core.quota import consume_quota
from app.modules.places.cache import TtlCache
from app.modules.places.client import PlaceNotFound, Places, PlacesUnavailable
from app.modules.places.schemas import PlaceOut, PlaceSuggestion
from app.modules.trips.service import today

router = APIRouter(prefix="/places", tags=["places"])

SEARCH_TTL_S = 15 * 60
PHOTO_NAME = re.compile(r"^places/[A-Za-z0-9_-]{1,300}/photos/[A-Za-z0-9_-]{1,600}$")

Q = Annotated[str, Query(min_length=1, max_length=200)]
Lat = Annotated[float | None, Query(ge=-90, le=90)]
Lng = Annotated[float | None, Query(ge=-180, le=180)]
SessionToken = Annotated[str | None, Query(max_length=100)]
SearchType = Literal["tourist_attraction", "restaurant", "cafe", "lodging"]


def _cache(request: Request) -> TtlCache:
    state = request.app.state
    cache = getattr(state, "places_cache", None)
    if cache is None:
        cache = state.places_cache = TtlCache(SEARCH_TTL_S)
    return cache


PHOTO_CACHE_ENTRIES = 300  # ~100 KB each: a few tens of MB per worker at most


def _photo_cache(request: Request) -> TtlCache:
    state = request.app.state
    cache = getattr(state, "place_photo_cache", None)
    if cache is None:
        cache = state.place_photo_cache = TtlCache(SEARCH_TTL_S, max_entries=PHOTO_CACHE_ENTRIES)
    return cache


def _location(lat: float | None, lng: float | None) -> tuple[float | None, float | None]:
    if (lat is None) != (lng is None):
        raise AppError("validation_error", "Cần cả lat và lng", 422)
    # ~1 km grid: nearby map positions share cache entries.
    if lat is None or lng is None:
        return None, None
    return round(lat, 2), round(lng, 2)


def _unavailable() -> AppError:
    return AppError(
        "places_unavailable", "Không tìm được địa điểm lúc này, vui lòng thử lại sau", 502
    )


def _not_found() -> AppError:
    return AppError("place_not_found", "Không tìm thấy địa điểm này", 404)


async def _quota(request: Request, session: DbSession, user: CurrentUser) -> None:
    settings = request.app.state.settings
    await consume_quota(session, user.id, "places", settings.quota_places_per_day, today(settings))


def _featured(places: list[PlaceOut]) -> list[PlaceOut]:
    """Spec "nổi bật": by Google rating, then number of ratings; unrated last."""
    return sorted(places, key=lambda p: (-(p.rating or 0), -(p.rating_count or 0)))


@router.get("/autocomplete")
async def autocomplete(
    request: Request,
    user: CurrentUser,
    session: DbSession,
    places: Places,
    q: Q,
    lat: Lat = None,
    lng: Lng = None,
    session_token: SessionToken = None,
) -> list[PlaceSuggestion]:
    text = q.strip()
    lat, lng = _location(lat, lng)
    key = ("autocomplete", text.casefold(), lat, lng)
    cache = _cache(request)
    if (hit := cache.get(key)) is not None:
        return hit
    await _quota(request, session, user)
    try:
        result = await places.autocomplete(text, lat, lng, session_token)
    except PlacesUnavailable:
        raise _unavailable() from None
    cache.set(key, result)
    return result


@router.get("/search")
async def search(
    request: Request,
    user: CurrentUser,
    session: DbSession,
    places: Places,
    q: Q,
    type: SearchType | None = None,  # noqa: A002 - public query parameter name
    lat: Lat = None,
    lng: Lng = None,
) -> list[PlaceOut]:
    text = q.strip()
    lat, lng = _location(lat, lng)
    key = ("search", text.casefold(), type, lat, lng)
    cache = _cache(request)
    if (hit := cache.get(key)) is not None:
        return hit
    await _quota(request, session, user)
    try:
        result = _featured(await places.text_search(text, type, lat, lng))
    except PlacesUnavailable:
        raise _unavailable() from None
    cache.set(key, result)
    return result


@router.get("/photo")
async def photo(
    request: Request,
    user: CurrentUser,
    session: DbSession,
    places: Places,
    name: Annotated[str, Query(max_length=1000)],
    max_px: Annotated[int, Query(ge=100, le=1600)] = 400,
) -> Response:
    """Streams a place photo so the app never sees the server key. Every Google photo call is
    billed, so photos have their own daily quota (QUOTA_PHOTOS_PER_DAY) and a short server cache;
    the app caches the image too."""
    if not PHOTO_NAME.match(name):
        raise AppError("validation_error", "Tên ảnh không hợp lệ", 422)
    await rate_limit.hit(session, f"place_photo:user:{user.id}", limit=600, window_seconds=3600)
    key = ("photo", name, max_px)
    cache = _photo_cache(request)
    if (hit := cache.get(key)) is not None:
        data, content_type = hit
    else:
        settings = request.app.state.settings
        await consume_quota(
            session, user.id, "photos", settings.quota_photos_per_day, today(settings)
        )
        try:
            data, content_type = await places.photo(name, max_px)
        except PlaceNotFound:
            raise _not_found() from None
        except PlacesUnavailable:
            raise _unavailable() from None
        if not content_type.startswith("image/"):
            raise _unavailable()
        cache.set(key, (data, content_type))
    return Response(
        content=data,
        media_type=content_type,
        headers={"Cache-Control": "private, max-age=86400"},
    )


@router.get("/{google_place_id}")
async def details(
    request: Request,
    user: CurrentUser,
    session: DbSession,
    places: Places,
    google_place_id: str,
    session_token: SessionToken = None,
) -> PlaceOut:
    if not re.fullmatch(r"[A-Za-z0-9_-]{1,300}", google_place_id):
        raise _not_found()
    key = ("details", google_place_id)
    cache = _cache(request)
    if (hit := cache.get(key)) is not None:
        return hit
    await _quota(request, session, user)
    try:
        result = await places.details(google_place_id, session_token)
    except PlaceNotFound:
        raise _not_found() from None
    except PlacesUnavailable:
        raise _unavailable() from None
    cache.set(key, result)
    return result
