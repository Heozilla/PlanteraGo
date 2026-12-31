from typing import Annotated

from fastapi import APIRouter, Depends, Request, Response

from app.core import rate_limit
from app.core.db import DbSession
from app.core.deps import CurrentUser, TripAccess, require_trip_role
from app.core.terms import require_terms
from app.modules.media.storage import Storage
from app.modules.trips import service
from app.modules.trips.schemas import (
    MemberOut,
    MemberRoleIn,
    TripCreate,
    TripOut,
    TripSummary,
    TripUpdate,
)

router = APIRouter(prefix="/trips", tags=["trips"])

Viewer = Annotated[TripAccess, Depends(require_trip_role("viewer"))]
Editor = Annotated[TripAccess, Depends(require_trip_role("editor"))]
Owner = Annotated[TripAccess, Depends(require_trip_role("owner"))]


@router.get("")
async def list_trips(
    request: Request, user: CurrentUser, session: DbSession, storage: Storage
) -> list[TripSummary]:
    return await service.list_trips(session, storage, request.app.state.settings, user)


@router.post("", status_code=201, dependencies=[Depends(require_terms)])
async def create_trip(
    body: TripCreate, user: CurrentUser, session: DbSession, storage: Storage
) -> TripOut:
    await rate_limit.hit(session, f"create_trip:user:{user.id}", limit=30, window_seconds=3600)
    return await service.create_trip(session, storage, user, body)


@router.get("/{trip_id}")
async def get_trip(access: Viewer, session: DbSession, storage: Storage) -> TripOut:
    return await service.trip_out(
        session, storage, access.trip, access.member.role, access.member.user_id
    )


@router.patch("/{trip_id}", dependencies=[Depends(require_terms)])
async def update_trip(
    body: TripUpdate, access: Editor, user: CurrentUser, session: DbSession, storage: Storage
) -> TripOut:
    return await service.update_trip(session, storage, user, access, body)


@router.delete("/{trip_id}", status_code=204)
async def delete_trip(access: Owner, session: DbSession) -> Response:
    await service.delete_trip(session, access)
    return Response(status_code=204)


@router.get("/{trip_id}/members")
async def list_members(access: Viewer, session: DbSession, storage: Storage) -> list[MemberOut]:
    return await service.list_members(session, storage, access)


@router.patch("/{trip_id}/members/{user_id}")
async def change_member_role(
    user_id: str, body: MemberRoleIn, access: Owner, session: DbSession, storage: Storage
) -> MemberOut:
    return await service.change_role(session, storage, access, user_id, body)


@router.delete("/{trip_id}/members/{user_id}", status_code=204)
async def remove_member(user_id: str, access: Owner, session: DbSession) -> Response:
    await service.remove_member(session, access, user_id)
    return Response(status_code=204)


@router.post("/{trip_id}/leave", status_code=204)
async def leave_trip(access: Viewer, session: DbSession) -> Response:
    await service.leave(session, access)
    return Response(status_code=204)
