from typing import Annotated

from fastapi import APIRouter, Depends, Request, Response

from app.core import rate_limit
from app.core.db import DbSession
from app.core.deps import CurrentUser, TripAccess, require_trip_role
from app.core.errors import AppError
from app.core.terms import require_terms
from app.modules.invites import service
from app.modules.invites.schemas import (
    Code,
    InviteCreate,
    InviteOut,
    InvitePreview,
    JoinIn,
    JoinOut,
    Token,
)

router = APIRouter(tags=["invites"])

Editor = Annotated[TripAccess, Depends(require_trip_role("editor"))]
Owner = Annotated[TripAccess, Depends(require_trip_role("owner"))]


@router.get("/trips/{trip_id}/invites")
async def list_invites(access: Editor, session: DbSession) -> list[InviteOut]:
    return await service.list_invites(session, access)


@router.post("/trips/{trip_id}/invites", status_code=201, dependencies=[Depends(require_terms)])
async def create_invite(
    body: InviteCreate, request: Request, access: Editor, user: CurrentUser, session: DbSession
) -> InviteOut:
    await rate_limit.hit(session, f"create_invite:user:{user.id}", limit=30, window_seconds=3600)
    return await service.create_invite(session, request.app.state.settings, access, user, body)


@router.delete("/trips/{trip_id}/invites/{invite_id}", status_code=204)
async def revoke_invite(invite_id: str, access: Owner, session: DbSession) -> Response:
    await service.revoke_invite(session, access, invite_id)
    return Response(status_code=204)


@router.get("/invites/preview")
async def preview(
    user: CurrentUser, session: DbSession, code: Code | None = None, token: Token | None = None
) -> InvitePreview:
    if (code is None) == (token is None):
        raise AppError("validation_error", "Cần mã phòng hoặc link mời", 422)
    # Room codes are short: limit guessing.
    await rate_limit.hit(session, f"invite_lookup:user:{user.id}", limit=20, window_seconds=60)
    if code is not None:
        return await service.preview_by_code(session, code, user)
    return await service.preview_by_token(session, token or "", user)


@router.post("/invites/join", dependencies=[Depends(require_terms)])
async def join(body: JoinIn, user: CurrentUser, session: DbSession) -> JoinOut:
    await rate_limit.hit(session, f"invite_lookup:user:{user.id}", limit=20, window_seconds=60)
    return await service.join(session, user, code=body.code, token=body.token)
