"""Invites by room code or link, previews and joining."""

import secrets
import uuid
from datetime import UTC, datetime, timedelta

from sqlalchemy import ColumnElement, func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.deps import ROLE_RANK, TripAccess, forbidden
from app.core.errors import AppError
from app.core.security import hash_token
from app.models import Trip, TripBan, TripInvite, TripMember, User, UserBlock
from app.modules.invites.schemas import InviteCreate, InviteOut, InvitePreview, JoinOut

ROOM_CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"  # no 0/O, 1/I
ROOM_CODE_LENGTH = 6
MAX_MEMBERS = 50


def invite_invalid() -> AppError:
    return AppError(
        "invite_invalid", "Mã mời hoặc link mời không đúng, đã hết hạn hoặc đã bị thu hồi", 404
    )


def normalize_code(code: str) -> str:
    return code.strip().upper()


async def generate_room_code(session: AsyncSession) -> str:
    for _ in range(5):
        code = "".join(secrets.choice(ROOM_CODE_ALPHABET) for _ in range(ROOM_CODE_LENGTH))
        taken = await session.scalar(select(TripInvite.id).where(TripInvite.room_code == code))
        if taken is None:
            return code
    raise RuntimeError("could not find a free room code")


def _to_out(invite: TripInvite, link_url: str | None = None) -> InviteOut:
    return InviteOut(
        id=invite.id,
        role=invite.role,
        room_code=invite.room_code,
        link_url=link_url,
        expires_at=invite.expires_at,
        use_count=invite.use_count,
        created_by=invite.created_by,
    )


async def create_invite(
    session: AsyncSession, settings: Settings, access: TripAccess, user: User, body: InviteCreate
) -> InviteOut:
    # Editors may only invite viewers; owners may invite editors too.
    if ROLE_RANK[body.role] >= ROLE_RANK[access.member.role]:
        raise forbidden()
    token = secrets.token_urlsafe(32)
    invite = TripInvite(
        trip_id=access.trip.id,
        created_by=user.id,
        role=body.role,
        room_code=await generate_room_code(session),
        link_token_hash=hash_token(token),
        expires_at=datetime.now(UTC) + timedelta(days=body.expires_in_days),
        use_count=0,
    )
    session.add(invite)
    await session.commit()
    return _to_out(invite, f"{settings.public_web_url}/j/{token}")


def _active(now: datetime) -> ColumnElement[bool]:
    return (TripInvite.revoked_at.is_(None)) & (TripInvite.expires_at > now)


async def list_invites(session: AsyncSession, access: TripAccess) -> list[InviteOut]:
    invites = await session.scalars(
        select(TripInvite)
        .where(TripInvite.trip_id == access.trip.id, _active(datetime.now(UTC)))
        .order_by(TripInvite.created_at)
    )
    return [_to_out(i) for i in invites]


async def revoke_invite(session: AsyncSession, access: TripAccess, invite_id: str) -> None:
    try:
        iid = uuid.UUID(invite_id)
    except ValueError:
        iid = None
    invite = (
        await session.scalar(
            select(TripInvite).where(TripInvite.id == iid, TripInvite.trip_id == access.trip.id)
        )
        if iid
        else None
    )
    if invite is None:
        raise AppError("invite_not_found", "Không tìm thấy lời mời", 404)
    if invite.revoked_at is None:
        invite.revoked_at = datetime.now(UTC)
        await session.commit()


async def find_valid(
    session: AsyncSession, *, code: str | None, token: str | None
) -> tuple[TripInvite, Trip]:
    if code is not None:
        condition = TripInvite.room_code == normalize_code(code)
    elif token is not None:
        condition = TripInvite.link_token_hash == hash_token(token.strip())
    else:
        raise invite_invalid()
    row = (
        await session.execute(
            select(TripInvite, Trip)
            .join(Trip, Trip.id == TripInvite.trip_id)
            .where(condition, _active(datetime.now(UTC)), Trip.deleted_at.is_(None))
        )
    ).one_or_none()
    if row is None:
        raise invite_invalid()
    invite, trip = row
    return invite, trip


async def check_invitation(
    session: AsyncSession, invite: TripInvite, trip: Trip, user: User
) -> None:
    if await session.get(TripBan, (trip.id, user.id)):
        raise invite_invalid()
    if await session.scalar(
        select(UserBlock.blocked_id).where(
            UserBlock.user_id == user.id,
            UserBlock.blocked_id.in_([trip.owner_id, invite.created_by]),
        )
    ):
        raise invite_invalid()


async def _preview(
    session: AsyncSession, invite: TripInvite, trip: Trip, user: User | None
) -> InvitePreview:
    if user:
        await check_invitation(session, invite, trip, user)
    owner = await session.get(User, trip.owner_id)
    member_count = await session.scalar(
        select(func.count()).select_from(TripMember).where(TripMember.trip_id == trip.id)
    )
    already = user is not None and (await session.get(TripMember, (trip.id, user.id)) is not None)
    return InvitePreview(
        trip_id=trip.id,
        trip_name=trip.name,
        owner_name=owner.display_name if owner else "",
        start_date=trip.start_date,
        end_date=trip.end_date,
        member_count=member_count or 0,
        role=invite.role,
        already_member=already,
    )


async def preview_by_code(session: AsyncSession, code: str, user: User | None) -> InvitePreview:
    invite, trip = await find_valid(session, code=code, token=None)
    return await _preview(session, invite, trip, user)


async def join_page_data(session: AsyncSession, token: str) -> tuple[InvitePreview, str] | None:
    """For the public /j/<token> page: the preview and the room code, or None if not valid."""
    try:
        invite, trip = await find_valid(session, code=None, token=token)
    except AppError:
        return None
    return await _preview(session, invite, trip, None), invite.room_code


async def preview_by_token(session: AsyncSession, token: str, user: User | None) -> InvitePreview:
    """Also used without a user by the public /j/<token> web page (Task 12)."""
    invite, trip = await find_valid(session, code=None, token=token)
    return await _preview(session, invite, trip, user)


async def join(
    session: AsyncSession, user: User, *, code: str | None, token: str | None
) -> JoinOut:
    invite, trip = await find_valid(session, code=code, token=token)
    # Serialize joins per trip so the member limit holds under concurrent joins.
    await session.refresh(trip, with_for_update=True)
    await session.refresh(invite, with_for_update=True)
    if trip.deleted_at or invite.revoked_at or invite.expires_at <= datetime.now(UTC):
        raise invite_invalid()
    await check_invitation(session, invite, trip, user)
    member = await session.get(TripMember, (trip.id, user.id), with_for_update=True)
    if member is not None:
        # An invite never lowers a role; a higher one upgrades.
        if ROLE_RANK[invite.role] > ROLE_RANK[member.role]:
            member.role = invite.role
            trip.members_changed_at = func.clock_timestamp()  # type: ignore[assignment]
            invite.use_count += 1
            await session.commit()
        return JoinOut(trip_id=trip.id, role=member.role)
    count = await session.scalar(
        select(func.count()).select_from(TripMember).where(TripMember.trip_id == trip.id)
    )
    if (count or 0) >= MAX_MEMBERS:
        raise AppError("trip_full", f"Chuyến đi đã đủ {MAX_MEMBERS} thành viên", 409)
    session.add(TripMember(trip_id=trip.id, user_id=user.id, role=invite.role))
    invite.use_count += 1
    trip.members_changed_at = func.clock_timestamp()  # type: ignore[assignment]
    await session.commit()
    return JoinOut(trip_id=trip.id, role=invite.role)
