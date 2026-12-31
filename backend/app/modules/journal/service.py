"""Trip journal: members who can edit write memories (text and photos) for a trip day,
optionally tied to an itinerary item. Authors edit their own entries; the owner may remove any."""

import uuid
from datetime import date

from sqlalchemy import func, select, true
from sqlalchemy.dialects.postgresql import array
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.deps import TripAccess
from app.core.errors import AppError
from app.models import ItineraryItem, JournalEntry, Trip, User, UserBlock
from app.modules.itinerary.service import lock_trip_for_write
from app.modules.journal.schemas import JournalCreate, JournalOut, JournalUpdate
from app.modules.media.storage import (
    InvalidMediaKey,
    ObjectStorage,
    delete_quietly,
    require_owned_key,
)

MAX_ENTRIES = 500
DELETED_USER_NAME = "Người dùng đã xoá"


def entry_not_found() -> AppError:
    return AppError("journal_not_found", "Không tìm thấy bài nhật ký này", 404)


def _validation(message: str) -> AppError:
    return AppError("validation_error", message, 422)


def _forbidden() -> AppError:
    return AppError("forbidden", "Bạn không có quyền sửa bài nhật ký này", 403)


def _out(
    storage: ObjectStorage, entry: JournalEntry, author_name: str | None, access: TripAccess
) -> JournalOut:
    mine = entry.author_id == access.member.user_id
    return JournalOut(
        id=entry.id,
        day=entry.day,
        memory_time=entry.memory_time,
        item_id=entry.item_id,
        place_name=entry.place_name,
        text=entry.text,
        photo_keys=list(entry.photo_keys),
        photo_urls=[storage.public_url(k) for k in entry.photo_keys],
        author_name=author_name or DELETED_USER_NAME,
        mine=mine,
        can_delete=mine or access.member.role == "owner",
        created_at=entry.created_at,
    )


async def _get(session: AsyncSession, access: TripAccess, entry_id: str) -> JournalEntry:
    try:
        eid = uuid.UUID(entry_id)
    except ValueError:
        raise entry_not_found() from None
    entry = await session.get(JournalEntry, eid)
    if entry is None or entry.trip_id != access.trip.id:
        raise entry_not_found()
    return entry


def _check_day(trip: Trip, day: date) -> None:
    if not (trip.start_date <= day <= trip.end_date):
        raise _validation("Ngày phải nằm trong thời gian chuyến đi")


async def _item_title(session: AsyncSession, trip: Trip, item_id: uuid.UUID) -> str:
    item = await session.get(ItineraryItem, item_id)
    if item is None or item.trip_id != trip.id or item.deleted_at is not None:
        raise _validation("Địa điểm không thuộc lịch trình của chuyến đi")
    return item.title


async def _check_photos(
    session: AsyncSession,
    keys: list[str],
    user: User,
    already: set[str],
    entry_id: uuid.UUID | None = None,
) -> list[str]:
    unique = list(dict.fromkeys(keys))
    new = [k for k in unique if k not in already]
    for key in new:
        try:
            require_owned_key(key, "journal", user.id)
        except InvalidMediaKey:
            raise _validation("Ảnh không hợp lệ") from None
    if new:
        # One file per entry: deleting an entry deletes its photos, so they cannot be shared.
        used = await session.scalar(
            select(func.count())
            .select_from(JournalEntry)
            .where(JournalEntry.photo_keys.has_any(array(new)))
            .where(JournalEntry.id != entry_id if entry_id else true())
        )
        if used:
            raise _validation("Ảnh này đã dùng ở một bài nhật ký khác")
    return unique


async def list_entries(
    session: AsyncSession, storage: ObjectStorage, access: TripAccess
) -> list[JournalOut]:
    rows = await session.execute(
        select(JournalEntry, User.display_name)
        .outerjoin(User, User.id == JournalEntry.author_id)
        .where(
            JournalEntry.trip_id == access.trip.id,
            ~select(UserBlock)
            .where(
                UserBlock.user_id == access.member.user_id,
                UserBlock.blocked_id == JournalEntry.author_id,
            )
            .exists(),
        )
        .order_by(
            JournalEntry.day, JournalEntry.memory_time, JournalEntry.created_at, JournalEntry.id
        )
    )
    return [_out(storage, entry, name, access) for entry, name in rows]


async def create_entry(
    session: AsyncSession,
    storage: ObjectStorage,
    access: TripAccess,
    user: User,
    body: JournalCreate,
) -> JournalOut:
    trip = await lock_trip_for_write(session, access.trip.id)
    count = await session.scalar(
        select(func.count()).select_from(JournalEntry).where(JournalEntry.trip_id == trip.id)
    )
    if (count or 0) >= MAX_ENTRIES:
        raise _validation(f"Nhật ký tối đa {MAX_ENTRIES} bài")
    _check_day(trip, body.day)
    photos = await _check_photos(session, body.photo_keys, user, set())
    if not body.text and not photos:
        raise _validation("Hãy viết vài dòng hoặc thêm ít nhất một ảnh")
    place_name = await _item_title(session, trip, body.item_id) if body.item_id else None
    entry = JournalEntry(
        trip_id=trip.id,
        author_id=user.id,
        day=body.day,
        item_id=body.item_id,
        place_name=place_name,
        text=body.text,
        photo_keys=photos,
    )
    if body.memory_time is not None:
        entry.memory_time = body.memory_time
    session.add(entry)
    trip.journal_changed_at = func.clock_timestamp()  # type: ignore[assignment]
    await session.commit()
    await session.refresh(entry)
    return _out(storage, entry, user.display_name, access)


async def update_entry(
    session: AsyncSession,
    storage: ObjectStorage,
    access: TripAccess,
    user: User,
    entry_id: str,
    body: JournalUpdate,
) -> JournalOut:
    trip = await lock_trip_for_write(session, access.trip.id)
    entry = await _get(session, access, entry_id)
    if entry.author_id != user.id or access.member.role == "viewer":
        raise _forbidden()
    fields = body.model_fields_set
    # Unchanged values are not re-checked: the linked item may since have been deleted, or the
    # trip shortened, and the author must still be able to fix the text or photos.
    if "day" in fields and body.day != entry.day:
        if body.day is None:
            raise _validation("Thiếu ngày")
        _check_day(trip, body.day)
        entry.day = body.day
    if "memory_time" in fields:
        if body.memory_time is None:
            raise _validation("Thiếu giờ kỷ niệm")
        entry.memory_time = body.memory_time
    if "item_id" in fields and body.item_id != entry.item_id:
        entry.item_id = body.item_id
        entry.place_name = await _item_title(session, trip, body.item_id) if body.item_id else None
    if "text" in fields:
        entry.text = body.text or ""
    removed: list[str] = []
    if "photo_keys" in fields:
        old = list(entry.photo_keys)
        photos = await _check_photos(session, body.photo_keys or [], user, set(old), entry.id)
        removed = [k for k in old if k not in photos]
        entry.photo_keys = photos
    if not entry.text and not entry.photo_keys:
        raise _validation("Hãy viết vài dòng hoặc thêm ít nhất một ảnh")
    entry.updated_at = func.clock_timestamp()  # type: ignore[assignment]
    trip.journal_changed_at = func.clock_timestamp()  # type: ignore[assignment]
    await session.commit()
    await session.refresh(entry)
    for key in removed:
        await delete_quietly(session, storage, key)
    return _out(storage, entry, user.display_name, access)


async def delete_entry(
    session: AsyncSession, storage: ObjectStorage, access: TripAccess, user: User, entry_id: str
) -> None:
    trip = await lock_trip_for_write(session, access.trip.id)
    entry = await _get(session, access, entry_id)
    if entry.author_id != user.id and access.member.role != "owner":
        raise _forbidden()
    photos = list(entry.photo_keys)
    await session.delete(entry)
    trip.journal_changed_at = func.clock_timestamp()  # type: ignore[assignment]
    await session.commit()
    for key in photos:
        await delete_quietly(session, storage, key)


async def discard_unused_photos(
    session: AsyncSession, storage: ObjectStorage, user: User, keys: list[str]
) -> None:
    """Deletes photos the user uploaded for a journal post they then abandoned. Keys that are not
    the user's own journal uploads, or that an entry uses, are left alone."""
    mine = []
    for key in dict.fromkeys(keys):
        try:
            require_owned_key(key, "journal", user.id)
        except InvalidMediaKey:
            continue
        mine.append(key)
    if not mine:
        return
    used_rows = await session.scalars(
        select(JournalEntry.photo_keys).where(JournalEntry.photo_keys.has_any(array(mine)))
    )
    used = {k for keys_ in used_rows for k in keys_}
    for key in mine:
        if key not in used:
            await delete_quietly(session, storage, key)
