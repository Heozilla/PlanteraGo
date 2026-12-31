import uuid

from fastapi import APIRouter
from sqlalchemy import delete, func, select, update
from sqlalchemy.dialects.postgresql import insert

from app.core import rate_limit
from app.core.db import DbSession
from app.core.deps import CurrentUser, forbidden, trip_not_found
from app.models import Trip, TripBan, TripMember, User, UserBlock
from app.modules.invites.schemas import JoinIn
from app.modules.invites.service import check_invitation, find_valid
from app.modules.safety.reports import Reason, ReportIn, submit
from app.modules.trips.router import Owner, Viewer
from app.modules.trips.service import remove_member

router = APIRouter(tags=["safety"])


@router.post("/trips/{trip_id}/reports", status_code=204)
async def report(body: ReportIn, access: Viewer, user: CurrentUser, session: DbSession) -> None:
    await rate_limit.hit(session, f"reports:{user.id}", limit=20, window_seconds=3600)
    # Rate limiting commits. Recheck access after it, under the same lock as removals.
    trip = await session.get(Trip, access.trip.id, with_for_update=True)
    if (
        not trip
        or trip.deleted_at
        or not await session.get(TripMember, (trip.id, user.id), populate_existing=True)
    ):
        raise trip_not_found()
    await submit(session, user, trip, body, body.kind, body.target_id, body.photo_key)


class InviteReport(Reason, JoinIn):
    trip_id: uuid.UUID


@router.post("/invites/report", status_code=204)
async def report_invite(body: InviteReport, user: CurrentUser, session: DbSession) -> None:
    await rate_limit.hit(session, f"reports:{user.id}", limit=20, window_seconds=3600)
    invite, trip = await find_valid(session, code=body.code, token=body.token)
    await check_invitation(session, invite, trip, user)
    if body.trip_id != trip.id:
        raise trip_not_found()
    await submit(session, user, trip, body, "invite", invite.id)


async def _refresh_shared_trips(
    session: DbSession, user_id: uuid.UUID, blocked_id: uuid.UUID
) -> None:
    # Refresh the same account on other devices via the existing changes feed.
    await session.execute(
        update(Trip)
        .where(
            Trip.id.in_(select(TripMember.trip_id).where(TripMember.user_id == user_id)),
            Trip.id.in_(select(TripMember.trip_id).where(TripMember.user_id == blocked_id)),
        )
        .values(
            members_changed_at=func.clock_timestamp(), journal_changed_at=func.clock_timestamp()
        )
    )
    await session.commit()


@router.put("/trips/{trip_id}/blocks/{user_id}", status_code=204)
async def block(user_id: uuid.UUID, access: Viewer, user: CurrentUser, session: DbSession) -> None:
    await rate_limit.hit(session, f"blocks:{user.id}", limit=60, window_seconds=60)
    if user_id == user.id or not await session.get(TripMember, (access.trip.id, user_id)):
        raise forbidden()
    changed = await session.scalar(
        insert(UserBlock)
        .values(user_id=user.id, blocked_id=user_id)
        .on_conflict_do_nothing()
        .returning(UserBlock.blocked_id)
    )
    if changed:
        await _refresh_shared_trips(session, user.id, user_id)


@router.get("/me/blocks")
async def blocked(user: CurrentUser, session: DbSession) -> list[dict]:
    rows = await session.execute(
        select(User.id, User.display_name)
        .join(UserBlock, UserBlock.blocked_id == User.id)
        .where(UserBlock.user_id == user.id)
        .order_by(User.display_name)
    )
    return [dict(user_id=uid, display_name=name) for uid, name in rows]


@router.delete("/me/blocks/{user_id}", status_code=204)
async def unblock(user_id: uuid.UUID, user: CurrentUser, session: DbSession) -> None:
    changed = await session.scalar(
        delete(UserBlock)
        .where(UserBlock.user_id == user.id, UserBlock.blocked_id == user_id)
        .returning(UserBlock.blocked_id)
    )
    if changed:
        await _refresh_shared_trips(session, user.id, user_id)


@router.put("/trips/{trip_id}/bans/{user_id}", status_code=204)
async def ban(user_id: str, access: Owner, session: DbSession) -> None:
    await remove_member(session, access, user_id, ban=True)


@router.get("/trips/{trip_id}/bans")
async def bans(access: Owner, session: DbSession) -> list[dict]:
    rows = await session.execute(
        select(User.id, User.display_name)
        .join(TripBan, TripBan.user_id == User.id)
        .where(TripBan.trip_id == access.trip.id)
        .order_by(User.display_name)
    )
    return [dict(user_id=uid, display_name=name) for uid, name in rows]


@router.delete("/trips/{trip_id}/bans/{user_id}", status_code=204)
async def unban(user_id: uuid.UUID, access: Owner, session: DbSession) -> None:
    trip = await session.get(Trip, access.trip.id, with_for_update=True)
    if not trip or trip.deleted_at or trip.owner_id != access.member.user_id:
        raise forbidden()
    await session.execute(
        delete(TripBan).where(TripBan.trip_id == trip.id, TripBan.user_id == user_id)
    )
    await session.commit()
