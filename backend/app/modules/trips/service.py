"""Trips and their members."""

import uuid
from collections import defaultdict
from datetime import UTC, date, datetime
from zoneinfo import ZoneInfo

from sqlalchemy import func, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.deps import ROLE_RANK, TripAccess, forbidden
from app.core.errors import AppError
from app.core.versioning import bump_version
from app.models import ItineraryItem, Place, Province, Trip, TripMember, User
from app.modules.media.storage import (
    InvalidMediaKey,
    ObjectStorage,
    delete_quietly,
    media_url,
    require_owned_key,
)
from app.modules.places.schemas import to_place
from app.modules.places.service import upsert_place
from app.modules.trips.schemas import (
    MAX_TRIP_DAYS,
    MemberAvatar,
    MemberOut,
    MemberRoleIn,
    TripCreate,
    TripOut,
    TripSummary,
    TripUpdate,
)

MAX_AVATARS = 5


def _validation(message: str) -> AppError:
    return AppError("validation_error", message, 422)


def _check_dates(start: date, end: date) -> None:
    if end < start:
        raise _validation("Ngày kết thúc không được trước ngày bắt đầu")
    if (end - start).days + 1 > MAX_TRIP_DAYS:
        raise _validation(f"Chuyến đi dài tối đa {MAX_TRIP_DAYS} ngày")


async def _check_province(session: AsyncSession, code: str) -> None:
    if await session.get(Province, code) is None:
        raise AppError("province_not_found", "Không tìm thấy tỉnh/thành này", 404)


def _check_cover(key: str, user: User) -> None:
    try:
        require_owned_key(key, "trip_cover", user.id)
    except InvalidMediaKey as exc:
        raise AppError(
            "invalid_media_key", "Ảnh không hợp lệ, vui lòng tải ảnh lên lại", 400
        ) from exc


async def _members(
    session: AsyncSession, trip_ids: list[uuid.UUID]
) -> dict[uuid.UUID, list[tuple[TripMember, User]]]:
    """Members of each trip: owner first, then editors, then viewers, each by join time."""
    rows = await session.execute(
        select(TripMember, User)
        .join(User, User.id == TripMember.user_id)
        .where(TripMember.trip_id.in_(trip_ids))
        .order_by(TripMember.joined_at, User.id)
    )
    grouped: dict[uuid.UUID, list[tuple[TripMember, User]]] = defaultdict(list)
    for member, user in rows:
        grouped[member.trip_id].append((member, user))
    for members in grouped.values():
        members.sort(key=lambda mu: -ROLE_RANK[mu[0].role])  # stable: keeps join order
    return grouped


def _summary_fields(
    storage: ObjectStorage, trip: Trip, my_role: str, members: list[tuple[TripMember, User]]
) -> dict:
    return {
        "id": trip.id,
        "name": trip.name,
        "province_code": trip.province_code,
        "start_date": trip.start_date,
        "end_date": trip.end_date,
        "cover_url": media_url(storage, trip.cover_key),
        "my_role": my_role,
        "member_count": len(members),
        "member_avatars": [
            MemberAvatar(display_name=u.display_name, avatar_url=media_url(storage, u.avatar_key))
            for _, u in members[:MAX_AVATARS]
        ],
    }


async def trip_out(
    session: AsyncSession, storage: ObjectStorage, trip: Trip, my_role: str
) -> TripOut:
    members = (await _members(session, [trip.id]))[trip.id]
    destination = (
        await session.get(Place, trip.destination_place_id) if trip.destination_place_id else None
    )
    return TripOut(
        **_summary_fields(storage, trip, my_role, members),
        destination=to_place(destination) if destination else None,
        owner_id=trip.owner_id,
        version=trip.version,
        updated_at=trip.updated_at,
    )


def today(settings: Settings) -> date:
    return datetime.now(ZoneInfo(settings.timezone)).date()


async def list_trips(
    session: AsyncSession, storage: ObjectStorage, settings: Settings, user: User
) -> list[TripSummary]:
    """Upcoming and ongoing trips by start date, then past trips, most recent first."""
    result = await session.execute(
        select(Trip, TripMember.role)
        .join(TripMember, TripMember.trip_id == Trip.id)
        .where(TripMember.user_id == user.id, Trip.deleted_at.is_(None))
    )
    trips = [(trip, role) for trip, role in result]
    now = today(settings)
    upcoming = sorted(
        (r for r in trips if r[0].end_date >= now), key=lambda r: (r[0].start_date, r[0].name)
    )
    past = sorted(
        (r for r in trips if r[0].end_date < now),
        key=lambda r: (r[0].end_date, r[0].name),
        reverse=True,
    )
    members = await _members(session, [t.id for t, _ in trips])
    return [
        TripSummary(**_summary_fields(storage, trip, role, members[trip.id]))
        for trip, role in upcoming + past
    ]


async def create_trip(
    session: AsyncSession, storage: ObjectStorage, user: User, body: TripCreate
) -> TripOut:
    _check_dates(body.start_date, body.end_date)
    await _check_province(session, body.province_code)
    if body.cover_key is not None:
        _check_cover(body.cover_key, user)
    place = await upsert_place(session, body.destination) if body.destination else None
    trip = Trip(
        owner_id=user.id,
        name=body.name,
        province_code=body.province_code,
        destination_place_id=place.id if place else None,
        start_date=body.start_date,
        end_date=body.end_date,
        cover_key=body.cover_key,
        version=1,
    )
    session.add(trip)
    await session.flush()
    session.add(TripMember(trip_id=trip.id, user_id=user.id, role="owner"))
    await session.commit()
    await session.refresh(trip)
    return await trip_out(session, storage, trip, "owner")


async def update_trip(
    session: AsyncSession,
    storage: ObjectStorage,
    user: User,
    access: TripAccess,
    body: TripUpdate,
) -> TripOut:
    # Lock the row so two concurrent edits cannot both pass the version check.
    trip = (
        await session.execute(
            select(Trip)
            .where(Trip.id == access.trip.id)
            .with_for_update()
            .execution_options(populate_existing=True)
        )
    ).scalar_one()
    current = await trip_out(session, storage, trip, access.member.role)
    bump_version(trip, body.version, lambda: current)

    fields = body.model_fields_set
    for name in ("name", "province_code", "start_date", "end_date"):
        if name in fields and getattr(body, name) is None:
            raise _validation("Thiếu thông tin bắt buộc của chuyến đi")
    # Fields sent as null were rejected above, so None here means "not sent".
    start = body.start_date if body.start_date is not None else trip.start_date
    end = body.end_date if body.end_date is not None else trip.end_date
    _check_dates(start, end)
    await _apply_date_shrink(session, trip, start, end, confirm=body.confirm_delete_items)
    if body.province_code is not None and body.province_code != trip.province_code:
        await _check_province(session, body.province_code)

    old_cover = trip.cover_key
    if "cover_key" in fields and body.cover_key != old_cover:
        if body.cover_key is not None:
            _check_cover(body.cover_key, user)
        trip.cover_key = body.cover_key
    if "destination" in fields:
        place = await upsert_place(session, body.destination) if body.destination else None
        trip.destination_place_id = place.id if place else None
    for name in ("name", "province_code", "start_date", "end_date"):
        if name in fields:
            setattr(trip, name, getattr(body, name))
    # Taken while holding the row lock: the changes feed relies on it (see itinerary service).
    trip.updated_at = func.clock_timestamp()  # type: ignore[assignment]

    await session.commit()
    await session.refresh(trip)
    if old_cover and old_cover != trip.cover_key:
        await delete_cover_if_unused(session, storage, old_cover)
    return await trip_out(session, storage, trip, access.member.role)


async def delete_cover_if_unused(session: AsyncSession, storage: ObjectStorage, key: str) -> None:
    """Remove a cover file once no trip (deleted ones included) points at it any more."""
    still_used = await session.scalar(select(Trip.id).where(Trip.cover_key == key).limit(1))
    if still_used is None:
        await delete_quietly(storage, key)


async def _apply_date_shrink(
    session: AsyncSession, trip: Trip, start: date, end: date, *, confirm: bool
) -> None:
    """Items on days outside the new dates: refuse with their count, or soft-delete them when
    the caller confirmed."""
    outside = (
        ItineraryItem.trip_id == trip.id,
        ItineraryItem.deleted_at.is_(None),
        (ItineraryItem.day < start) | (ItineraryItem.day > end),
    )
    count = await session.scalar(select(func.count()).select_from(ItineraryItem).where(*outside))
    if not count:
        return
    if not confirm:
        raise AppError(
            "items_outside_range",
            f"Có {count} mục lịch trình nằm ngoài ngày mới của chuyến đi",
            409,
            extra={"count": count},
        )
    await session.execute(
        update(ItineraryItem)
        .where(*outside)
        .values(
            deleted_at=func.clock_timestamp(),
            updated_at=func.clock_timestamp(),
            version=ItineraryItem.version + 1,
        )
    )


async def delete_trip(session: AsyncSession, storage: ObjectStorage, access: TripAccess) -> None:
    """Soft delete: the trip disappears for every member (kept for the changes feed). Its cover
    is not needed any more, so the file goes too."""
    await _lock_as_owner(session, access)
    cover = access.trip.cover_key
    access.trip.deleted_at = datetime.now(UTC)
    access.trip.cover_key = None
    access.trip.updated_at = func.clock_timestamp()  # type: ignore[assignment]
    await session.commit()
    if cover:
        await delete_cover_if_unused(session, storage, cover)


async def list_members(
    session: AsyncSession, storage: ObjectStorage, access: TripAccess
) -> list[MemberOut]:
    members = (await _members(session, [access.trip.id]))[access.trip.id]
    return [
        MemberOut(
            user_id=u.id,
            display_name=u.display_name,
            avatar_url=media_url(storage, u.avatar_key),
            role=m.role,
            joined_at=m.joined_at,
        )
        for m, u in members
    ]


def _owner_immutable() -> AppError:
    return AppError(
        "owner_immutable",
        "Không thể đổi quyền hoặc xoá chủ chuyến đi; hãy chuyển quyền chủ cho người khác",
        400,
    )


async def _lock_membership(session: AsyncSession, access: TripAccess) -> TripMember:
    """Lock the trip row and re-read the caller's membership under that lock.

    The role in `access` was read before the lock, so two member changes sent together (a double
    tap on "transfer ownership") could both act as owner. Every member change takes this lock
    first, so the second one sees what the first one committed.
    """
    trip = (
        await session.execute(
            select(Trip)
            .where(Trip.id == access.trip.id)
            .with_for_update()
            .execution_options(populate_existing=True)
        )
    ).scalar_one()
    member = (
        await session.execute(
            select(TripMember)
            .where(TripMember.trip_id == trip.id, TripMember.user_id == access.member.user_id)
            .execution_options(populate_existing=True)
        )
    ).scalar_one_or_none()
    if member is None:
        raise AppError("trip_not_found", "Không tìm thấy chuyến đi", 404)
    access.trip, access.member = trip, member
    return member


async def _lock_as_owner(session: AsyncSession, access: TripAccess) -> None:
    if (await _lock_membership(session, access)).role != "owner":
        raise forbidden()


async def _target_member(session: AsyncSession, access: TripAccess, user_id: str) -> TripMember:
    try:
        uid = uuid.UUID(user_id)
    except ValueError:
        uid = None
    if uid == access.member.user_id:
        raise _owner_immutable()
    member = (
        await session.get(TripMember, (access.trip.id, uid), with_for_update=True) if uid else None
    )
    if member is None:
        raise AppError("member_not_found", "Người này không còn trong chuyến đi", 404)
    return member


def _member_out(storage: ObjectStorage, member: TripMember, user: User) -> MemberOut:
    return MemberOut(
        user_id=user.id,
        display_name=user.display_name,
        avatar_url=media_url(storage, user.avatar_key),
        role=member.role,
        joined_at=member.joined_at,
    )


async def change_role(
    session: AsyncSession,
    storage: ObjectStorage,
    access: TripAccess,
    user_id: str,
    body: MemberRoleIn,
) -> MemberOut:
    """Owner only. Giving `owner` transfers ownership; the previous owner becomes an editor."""
    await _lock_as_owner(session, access)
    member = await _target_member(session, access, user_id)
    if body.role == "owner":
        access.member.role = "editor"
        access.trip.owner_id = member.user_id
    member.role = body.role
    access.trip.members_changed_at = func.clock_timestamp()  # type: ignore[assignment]
    await session.commit()
    user = (await session.execute(select(User).where(User.id == member.user_id))).scalar_one()
    return _member_out(storage, member, user)


async def remove_member(session: AsyncSession, access: TripAccess, user_id: str) -> None:
    await _lock_as_owner(session, access)
    member = await _target_member(session, access, user_id)
    await session.delete(member)
    access.trip.members_changed_at = func.clock_timestamp()  # type: ignore[assignment]
    await session.commit()


async def leave(session: AsyncSession, access: TripAccess) -> None:
    await _lock_membership(session, access)
    if access.member.role == "owner":
        raise AppError(
            "owner_must_transfer",
            "Bạn là chủ chuyến đi, hãy chuyển quyền chủ cho người khác trước khi rời",
            400,
        )
    await session.delete(access.member)
    access.trip.members_changed_at = func.clock_timestamp()  # type: ignore[assignment]
    await session.commit()
