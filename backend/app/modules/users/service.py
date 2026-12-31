"""Profile and visited provinces."""

import uuid
from datetime import UTC, date, datetime

from sqlalchemy import delete, exists, func, select, update
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import AppError
from app.core.security import verify_password
from app.core.terms import TERMS_VERSION
from app.models import (
    JournalEntry,
    Province,
    RefreshToken,
    Trip,
    TripMember,
    User,
    VisitedProvince,
    VisitedProvinceDismissal,
)
from app.modules.auth.google import GoogleVerifier, InvalidGoogleToken
from app.modules.media.storage import (
    InvalidMediaKey,
    ObjectStorage,
    delete_quietly,
    require_owned_key,
)
from app.modules.users.schemas import DeleteMeIn, MeUpdate


async def accept_terms(session: AsyncSession, user: User, version: int) -> None:
    # A retry or simultaneous acceptance on a second device keeps the first timestamp.
    await session.refresh(user, with_for_update=True)
    previous = user.accepted_terms_version
    if version != TERMS_VERSION or (previous is not None and previous > version):
        raise AppError(
            "terms_version_changed",
            "Điều khoản đã thay đổi. Vui lòng đọc lại phiên bản mới trước khi đồng ý.",
            409,
            extra={"terms_version": TERMS_VERSION},
        )
    if previous != version or user.terms_accepted_at is None:
        user.accepted_terms_version = version
        user.terms_accepted_at = datetime.now(UTC)
    await session.commit()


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
        await delete_quietly(session, storage, old_avatar)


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


async def verify_reauth(user: User, body: DeleteMeIn, verifier: GoogleVerifier | None) -> None:
    """Password accounts confirm with the password; Google-only accounts (and Google-linked ones,
    as an alternative) with a fresh id_token for the same Google account."""
    if body.password is not None and user.password_hash is not None:
        if not verify_password(body.password, user.password_hash):
            raise AppError("wrong_password", "Mật khẩu không đúng", 400)
        return
    if body.id_token is not None and user.google_sub is not None:
        if verifier is None:
            raise AppError(
                "google_sign_in_unavailable", "Đăng nhập bằng Google tạm thời chưa khả dụng", 503
            )
        try:
            identity = await verifier.verify(body.id_token)
        except InvalidGoogleToken:
            raise AppError(
                "invalid_google_token", "Đăng nhập Google không hợp lệ, vui lòng thử lại", 401
            ) from None
        if identity.sub != user.google_sub:
            raise AppError(
                "reauth_failed", "Hãy đăng nhập lại bằng đúng tài khoản Google của bạn", 400
            )
        return
    raise AppError(
        "reauth_required",
        "Vui lòng nhập mật khẩu hoặc đăng nhập Google lại để xác nhận xoá tài khoản"
        if user.password_hash is not None and user.google_sub is not None
        else "Vui lòng nhập mật khẩu để xác nhận xoá tài khoản"
        if user.password_hash is not None
        else "Vui lòng đăng nhập Google lại để xác nhận xoá tài khoản",
        400,
    )


async def _hand_over(session: AsyncSession, trip: Trip, user_id: uuid.UUID) -> bool:
    """Transfer to the earliest editor or member. A deleted or solo trip must be removed."""
    if trip.deleted_at is not None:
        return False
    heir = await session.scalar(
        select(TripMember)
        .where(TripMember.trip_id == trip.id, TripMember.user_id != user_id)
        .order_by((TripMember.role != "editor"), TripMember.joined_at, TripMember.user_id)
        .limit(1)
        .with_for_update()
    )
    if heir is None:
        return False
    heir.role = "owner"
    trip.owner_id = heir.user_id
    trip.members_changed_at = func.clock_timestamp()  # type: ignore[assignment]
    return True


async def delete_account(session: AsyncSession, user: User, storage: ObjectStorage) -> None:
    """Hard-delete the user in one transaction. Owned trips go to another member or are
    removed; items they created stay (creator shown as deleted); tokens, visited provinces,
    memberships and dismissals cascade. Media files are removed after the commit."""
    trips = await session.scalars(
        select(Trip).where(Trip.owner_id == user.id).order_by(Trip.id).with_for_update()
    )
    dropped = [trip for trip in trips if not await _hand_over(session, trip, user.id)]

    # A trip deletion cascades to every journal entry. Collect the keys before that happens,
    # including other authors' photos only for trips that disappear altogether.
    photos = await session.scalars(
        delete(JournalEntry)
        .where(
            (JournalEntry.author_id == user.id)
            | JournalEntry.trip_id.in_([trip.id for trip in dropped])
        )
        .returning(JournalEntry.photo_keys)
    )
    files = {key for keys in photos for key in keys}
    for trip in dropped:
        await session.delete(trip)
    covers = {trip.cover_key for trip in dropped if trip.cover_key}
    if covers:
        # A transferred trip can still reference the same cover.
        await session.flush()
        used = await session.scalars(select(Trip.cover_key).where(Trip.cover_key.in_(covers)))
        files.update(covers.difference(used))
    if user.avatar_key:
        files.add(user.avatar_key)

    # Trips the user was only a member of: tell the other devices someone left.
    await session.execute(
        update(Trip)
        .where(Trip.id.in_(select(TripMember.trip_id).where(TripMember.user_id == user.id)))
        .where(Trip.owner_id != user.id)
        .values(
            members_changed_at=func.clock_timestamp(),
            expenses_changed_at=func.clock_timestamp(),
            packing_changed_at=func.clock_timestamp(),
            journal_changed_at=func.clock_timestamp(),
        )
    )
    await session.execute(delete(RefreshToken).where(RefreshToken.user_id == user.id))
    await session.delete(user)
    await session.commit()
    for key in files:
        await delete_quietly(session, storage, key)
