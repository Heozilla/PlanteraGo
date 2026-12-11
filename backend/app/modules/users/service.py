"""Profile and visited provinces."""

import uuid
from datetime import date

from sqlalchemy import delete, exists, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import AppError
from app.models import (
    Province,
    Trip,
    TripMember,
    User,
    VisitedProvince,
    VisitedProvinceDismissal,
)
from app.modules.media.storage import (
    InvalidMediaKey,
    ObjectStorage,
    delete_quietly,
    require_owned_key,
)
from app.modules.users.schemas import MeUpdate


def invalid_media_key() -> AppError:
    return AppError("invalid_media_key", "Ảnh không hợp lệ, vui lòng tải ảnh lên lại", 400)


async def update_me(
    session: AsyncSession, storage: ObjectStorage, user: User, body: MeUpdate
) -> None:
    fields = body.model_fields_set
    if "display_name" in fields:
        if body.display_name is None:
            raise AppError("validation_error", "Tên hiển thị không được để trống", 422)
        user.display_name = body.display_name
    old_avatar = user.avatar_key
    if "avatar_key" in fields:
        if body.avatar_key is not None:
            try:
                require_owned_key(body.avatar_key, "avatar", user.id)
            except InvalidMediaKey as exc:
                raise invalid_media_key() from exc
        user.avatar_key = body.avatar_key
    await session.commit()
    if old_avatar and old_avatar != user.avatar_key:
        await delete_quietly(storage, old_avatar)


async def list_provinces(session: AsyncSession) -> list[Province]:
    return list(await session.scalars(select(Province).order_by(Province.code)))


def _ended_trips_of(user_id: uuid.UUID, today: date):  # noqa: ANN202 - select()
    """Trips the user is in that are not deleted and ended before `today`."""
    return (
        select(Trip.id, Trip.province_code, Trip.end_date)
        .join(TripMember, TripMember.trip_id == Trip.id)
        .where(
            TripMember.user_id == user_id,
            Trip.deleted_at.is_(None),
            Trip.end_date < today,
        )
    )


async def sync_visited_from_trips(session: AsyncSession, user_id: uuid.UUID, today: date) -> None:
    """Add the destination province of every ended trip (source=trip), unless the user already
    has that province or removed it before (a dismissal for that trip)."""
    dismissed = exists().where(
        VisitedProvinceDismissal.user_id == user_id,
        VisitedProvinceDismissal.trip_id == Trip.id,
    )
    rows = await session.execute(
        _ended_trips_of(user_id, today).where(~dismissed).order_by(Trip.end_date, Trip.id)
    )
    added: set[str] = set()
    for trip_id, province_code, _ in rows:
        if province_code in added:
            continue  # the earliest trip to a province is the one recorded
        added.add(province_code)
        await session.execute(
            insert(VisitedProvince)
            .values(user_id=user_id, province_code=province_code, source="trip", trip_id=trip_id)
            .on_conflict_do_nothing(index_elements=["user_id", "province_code"])
        )
    if added:
        await session.commit()


async def list_visited(session: AsyncSession, user: User, today: date) -> list[VisitedProvince]:
    await sync_visited_from_trips(session, user.id, today)
    return list(
        await session.scalars(
            select(VisitedProvince)
            .where(VisitedProvince.user_id == user.id)
            .order_by(VisitedProvince.province_code)
        )
    )


async def _require_province(session: AsyncSession, code: str) -> None:
    if await session.get(Province, code) is None:
        raise AppError("province_not_found", "Không tìm thấy tỉnh/thành này", 404)


async def mark_visited(session: AsyncSession, user: User, code: str) -> None:
    """Idempotent; a row added automatically from a trip stays as it is."""
    await _require_province(session, code)
    await session.execute(
        insert(VisitedProvince)
        .values(user_id=user.id, province_code=code, source="manual")
        .on_conflict_do_nothing(index_elements=["user_id", "province_code"])
    )
    await session.commit()


async def unmark_visited(session: AsyncSession, user: User, code: str, today: date) -> None:
    """Remove a province; ended trips to it will not add it back (one dismissal per trip)."""
    await _require_province(session, code)
    trips = await session.execute(_ended_trips_of(user.id, today).where(Trip.province_code == code))
    trip_ids = [trip_id for trip_id, _, _ in trips]
    if trip_ids:
        await session.execute(
            insert(VisitedProvinceDismissal)
            .values([{"user_id": user.id, "trip_id": t} for t in trip_ids])
            .on_conflict_do_nothing()
        )
    await session.execute(
        delete(VisitedProvince).where(
            VisitedProvince.user_id == user.id, VisitedProvince.province_code == code
        )
    )
    await session.commit()
