"""Itinerary items and the per-trip changes feed.

Consistency of the feed: every write to a trip's items, members or the trip row itself holds a
row lock on the trip (FOR NO KEY UPDATE or FOR UPDATE) and stamps `updated_at` /
`members_changed_at` with clock_timestamp() while holding it. The feed takes FOR SHARE on the
same row before reading the clock, so any write it cannot see yet gets a later timestamp than the
`server_time` it returns. Polling with `since=server_time` therefore never misses a change.
"""

import uuid
from datetime import date, datetime, time

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import aliased

from app.core.deps import TripAccess
from app.core.errors import AppError
from app.core.versioning import bump_version
from app.models import ItineraryItem, Place, Trip, User
from app.modules.itinerary.schemas import ChangesOut, ItemCreate, ItemOut, ItemUpdate
from app.modules.media.storage import ObjectStorage
from app.modules.places.schemas import to_place
from app.modules.places.service import upsert_place
from app.modules.trips.service import trip_out

DELETED_USER_NAME = "Người dùng đã xoá"


def item_not_found() -> AppError:
    return AppError("item_not_found", "Không tìm thấy mục lịch trình này", 404)


async def lock_trip_for_write(session: AsyncSession, trip_id: uuid.UUID) -> Trip:
    """Lock the trip row (and reload it, so its dates are current) before writing items."""
    return (
        await session.execute(
            select(Trip)
            .where(Trip.id == trip_id)
            # key_share=True renders FOR NO KEY UPDATE: conflicts with the feed's FOR SHARE, yet
            # still lets the FK checks of new items (FOR KEY SHARE) through.
            .with_for_update(key_share=True)
            .execution_options(populate_existing=True)
        )
    ).scalar_one()


def _check_day(trip: Trip, day: date) -> None:
    if not (trip.start_date <= day <= trip.end_date):
        raise AppError("day_out_of_range", "Ngày này không nằm trong chuyến đi", 422)


def _to_out(item: ItineraryItem, place: Place | None, creator: User | None) -> ItemOut:
    return ItemOut(
        id=item.id,
        day=item.day,
        start_time=item.start_time,
        end_time=item.end_time,
        kind=item.kind,
        title=item.title,
        place=to_place(place) if place else None,
        note=item.note,
        est_cost_vnd=item.est_cost_vnd,
        created_by_name=creator.display_name if creator else DELETED_USER_NAME,
        version=item.version,
        updated_at=item.updated_at,
    )


async def _items(session: AsyncSession, *conditions: object) -> list[ItemOut]:
    creator = aliased(User)
    rows = await session.execute(
        select(ItineraryItem, Place, creator)
        .outerjoin(Place, Place.id == ItineraryItem.place_id)
        .outerjoin(creator, creator.id == ItineraryItem.created_by)
        .where(*conditions)  # type: ignore[arg-type]
        .order_by(ItineraryItem.day, ItineraryItem.start_time, ItineraryItem.created_at)
        .execution_options(populate_existing=True)
    )
    return [_to_out(item, place, user) for item, place, user in rows]


async def _item_out(session: AsyncSession, item_id: uuid.UUID) -> ItemOut:
    (out,) = await _items(session, ItineraryItem.id == item_id)
    return out


async def list_items(session: AsyncSession, access: TripAccess) -> list[ItemOut]:
    return await _items(
        session, ItineraryItem.trip_id == access.trip.id, ItineraryItem.deleted_at.is_(None)
    )


async def create_item(
    session: AsyncSession, access: TripAccess, user: User, body: ItemCreate
) -> ItemOut:
    trip = await lock_trip_for_write(session, access.trip.id)
    _check_day(trip, body.day)
    place = await upsert_place(session, body.place) if body.place else None
    item = ItineraryItem(
        trip_id=access.trip.id,
        day=body.day,
        start_time=body.start_time,
        end_time=body.end_time,
        kind=body.kind,
        title=body.title,
        place_id=place.id if place else None,
        note=body.note or None,
        est_cost_vnd=body.est_cost_vnd,
        created_by=user.id,
        version=1,
        updated_at=func.clock_timestamp(),
    )
    session.add(item)
    await session.commit()
    return await _item_out(session, item.id)


async def _locked_item(
    session: AsyncSession, access: TripAccess, item_id: str
) -> tuple[Trip, ItineraryItem]:
    try:
        iid = uuid.UUID(item_id)
    except ValueError:
        raise item_not_found() from None
    trip = await lock_trip_for_write(session, access.trip.id)
    item = (
        await session.execute(
            select(ItineraryItem)
            .where(
                ItineraryItem.id == iid,
                ItineraryItem.trip_id == access.trip.id,
                ItineraryItem.deleted_at.is_(None),
            )
            .with_for_update()
            .execution_options(populate_existing=True)
        )
    ).scalar_one_or_none()
    if item is None:
        raise item_not_found()
    return trip, item


_REQUIRED = ("day", "start_time", "kind", "title")


async def update_item(
    session: AsyncSession, access: TripAccess, item_id: str, body: ItemUpdate
) -> ItemOut:
    trip, item = await _locked_item(session, access, item_id)
    current = await _item_out(session, item.id)
    bump_version(item, body.version, lambda: current)

    fields = body.model_fields_set
    for name in _REQUIRED:
        if name in fields and getattr(body, name) is None:
            raise AppError("validation_error", "Thiếu thông tin bắt buộc của mục lịch trình", 422)
    if body.day is not None:
        _check_day(trip, body.day)
    start: time = body.start_time if body.start_time is not None else item.start_time
    end = body.end_time if "end_time" in fields else item.end_time
    if end is not None and end < start:
        raise AppError("validation_error", "Giờ kết thúc không được trước giờ bắt đầu", 422)

    for name in ("day", "start_time", "end_time", "kind", "title", "est_cost_vnd"):
        if name in fields:
            setattr(item, name, getattr(body, name))
    if "note" in fields:
        item.note = body.note or None
    if "place" in fields:
        place = await upsert_place(session, body.place) if body.place else None
        item.place_id = place.id if place else None
    item.updated_at = func.clock_timestamp()  # type: ignore[assignment]
    await session.commit()
    return await _item_out(session, item.id)


async def delete_item(session: AsyncSession, access: TripAccess, item_id: str) -> None:
    _, item = await _locked_item(session, access, item_id)
    item.deleted_at = func.clock_timestamp()  # type: ignore[assignment]
    item.updated_at = func.clock_timestamp()  # type: ignore[assignment]
    item.version += 1
    await session.commit()


async def changes(
    session: AsyncSession, storage: ObjectStorage, access: TripAccess, since: datetime
) -> ChangesOut:
    # Wait for in-flight writes to this trip, then read the clock (see module docstring).
    trip = (
        await session.execute(
            select(Trip)
            .where(Trip.id == access.trip.id)
            .with_for_update(read=True)
            .execution_options(populate_existing=True)
        )
    ).scalar_one()
    server_time: datetime = (await session.execute(select(func.clock_timestamp()))).scalar_one()
    changed = await _items(
        session, ItineraryItem.trip_id == trip.id, ItineraryItem.updated_at > since
    )
    deleted_ids = list(
        await session.scalars(
            select(ItineraryItem.id).where(
                ItineraryItem.trip_id == trip.id,
                ItineraryItem.updated_at > since,
                ItineraryItem.deleted_at.is_not(None),
            )
        )
    )
    deleted = set(deleted_ids)
    result = ChangesOut(
        server_time=server_time,
        trip=await trip_out(session, storage, trip, access.member.role, access.member.user_id)
        if trip.updated_at > since
        else None,
        items=[i for i in changed if i.id not in deleted],
        deleted_item_ids=deleted_ids,
        members_changed=trip.members_changed_at > since,
        expenses_changed=trip.expenses_changed_at > since,
        packing_changed=trip.packing_changed_at > since,
        journal_changed=trip.journal_changed_at > since,
    )
    await session.commit()  # release the share lock
    return result
