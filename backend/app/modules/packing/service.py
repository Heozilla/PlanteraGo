"""The trip's shared packing checklist: viewers read it, editors add, tick and remove items."""

import uuid
from datetime import UTC, datetime

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import aliased

from app.core.deps import TripAccess
from app.core.errors import AppError
from app.models import PackingItem, User
from app.modules.itinerary.service import lock_trip_for_write
from app.modules.packing.schemas import PackingCreate, PackingOut, PackingUpdate

MAX_ITEMS = 200
DELETED_USER_NAME = "Người dùng đã xoá"


def packing_not_found() -> AppError:
    return AppError("packing_item_not_found", "Không tìm thấy món đồ này", 404)


def _name(user_id: uuid.UUID | None, name: str | None) -> str | None:
    if user_id is None:
        return None
    return name or DELETED_USER_NAME


async def _out(session: AsyncSession, item: PackingItem) -> PackingOut:
    names = {
        u.id: u.display_name
        for u in (
            await session.execute(
                select(User).where(
                    User.id.in_([i for i in (item.checked_by, item.created_by) if i])
                )
            )
        ).scalars()
    }
    return PackingOut(
        id=item.id,
        title=item.title,
        checked=item.checked_at is not None,
        checked_by_name=_name(item.checked_by, names.get(item.checked_by))
        if item.checked_at
        else None,
        checked_at=item.checked_at,
        created_by_name=_name(item.created_by, names.get(item.created_by)),
        created_at=item.created_at,
    )


async def list_items(session: AsyncSession, access: TripAccess) -> list[PackingOut]:
    checker = aliased(User)
    creator = aliased(User)
    rows = await session.execute(
        select(PackingItem, checker.display_name, creator.display_name)
        .outerjoin(checker, checker.id == PackingItem.checked_by)
        .outerjoin(creator, creator.id == PackingItem.created_by)
        .where(PackingItem.trip_id == access.trip.id)
        .order_by(PackingItem.created_at, PackingItem.id)
    )
    return [
        PackingOut(
            id=item.id,
            title=item.title,
            checked=item.checked_at is not None,
            checked_by_name=_name(item.checked_by, checked_name) if item.checked_at else None,
            checked_at=item.checked_at,
            created_by_name=_name(item.created_by, created_name),
            created_at=item.created_at,
        )
        for item, checked_name, created_name in rows
    ]


async def create_item(
    session: AsyncSession, access: TripAccess, user: User, body: PackingCreate
) -> PackingOut:
    trip = await lock_trip_for_write(session, access.trip.id)
    count = await session.scalar(
        select(func.count()).select_from(PackingItem).where(PackingItem.trip_id == access.trip.id)
    )
    if (count or 0) >= MAX_ITEMS:
        raise AppError("validation_error", f"Danh sách tối đa {MAX_ITEMS} món", 422)
    item = PackingItem(trip_id=access.trip.id, title=body.title, created_by=user.id)
    session.add(item)
    trip.packing_changed_at = func.clock_timestamp()  # type: ignore[assignment]
    await session.commit()
    await session.refresh(item)
    return await _out(session, item)


async def _get(session: AsyncSession, access: TripAccess, item_id: str) -> PackingItem:
    try:
        iid = uuid.UUID(item_id)
    except ValueError:
        raise packing_not_found() from None
    item = await session.get(PackingItem, iid)
    if item is None or item.trip_id != access.trip.id:
        raise packing_not_found()
    return item


async def update_item(
    session: AsyncSession, access: TripAccess, user: User, item_id: str, body: PackingUpdate
) -> PackingOut:
    trip = await lock_trip_for_write(session, access.trip.id)
    item = await _get(session, access, item_id)
    if body.title is not None:
        item.title = body.title
    if body.checked is True and item.checked_at is None:
        item.checked_at = datetime.now(UTC)
        item.checked_by = user.id
    elif body.checked is False:
        item.checked_at = None
        item.checked_by = None
    trip.packing_changed_at = func.clock_timestamp()  # type: ignore[assignment]
    await session.commit()
    await session.refresh(item)
    return await _out(session, item)


async def delete_item(session: AsyncSession, access: TripAccess, item_id: str) -> None:
    trip = await lock_trip_for_write(session, access.trip.id)
    item = await _get(session, access, item_id)
    await session.delete(item)
    trip.packing_changed_at = func.clock_timestamp()  # type: ignore[assignment]
    await session.commit()
