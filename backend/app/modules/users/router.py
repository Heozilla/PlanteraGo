from fastapi import APIRouter, Depends, Request, Response

from app.core import rate_limit
from app.core.db import DbSession
from app.core.deps import CurrentUser
from app.core.terms import require_terms
from app.modules.auth.google import OptionalVerifier
from app.modules.media.storage import Storage, media_url
from app.modules.trips.service import today
from app.modules.users import service
from app.modules.users.schemas import (
    AcceptTermsIn,
    DeleteMeIn,
    Me,
    MeUpdate,
    ProvinceOut,
    VisitedOut,
    to_me,
)

router = APIRouter(tags=["users"])


@router.get("/me")
async def get_me(user: CurrentUser, storage: Storage) -> Me:
    return to_me(user, media_url(storage, user.avatar_key))


@router.post("/me/terms/accept")
async def accept_terms(
    body: AcceptTermsIn, user: CurrentUser, session: DbSession, storage: Storage
) -> Me:
    await service.accept_terms(session, user, body.version)
    return to_me(user, media_url(storage, user.avatar_key))


@router.patch("/me", dependencies=[Depends(require_terms)])
async def update_me(body: MeUpdate, user: CurrentUser, session: DbSession, storage: Storage) -> Me:
    await service.update_me(session, storage, user, body)
    return to_me(user, media_url(storage, user.avatar_key))


@router.delete("/me", status_code=204)
async def delete_me(
    body: DeleteMeIn,
    user: CurrentUser,
    session: DbSession,
    storage: Storage,
    verifier: OptionalVerifier,
) -> Response:
    """Google Play requires in-app account deletion. Needs a fresh password or Google sign-in."""
    await rate_limit.hit(session, f"delete_me:user:{user.id}", limit=5, window_seconds=900)
    await service.verify_reauth(user, body, verifier)
    await service.delete_account(session, user, storage)
    return Response(status_code=204)


@router.get("/provinces")
async def list_provinces(session: DbSession) -> list[ProvinceOut]:
    return [
        ProvinceOut.model_validate(p, from_attributes=True)
        for p in await service.list_provinces(session)
    ]


@router.get("/me/visited-provinces")
async def list_visited(request: Request, user: CurrentUser, session: DbSession) -> list[VisitedOut]:
    visited = await service.list_visited(session, user, today(request.app.state.settings))
    return [VisitedOut.model_validate(v, from_attributes=True) for v in visited]


@router.put("/me/visited-provinces/{code}", status_code=204)
async def mark_visited(code: str, user: CurrentUser, session: DbSession) -> Response:
    await service.mark_visited(session, user, code)
    return Response(status_code=204)


@router.delete("/me/visited-provinces/{code}", status_code=204)
async def unmark_visited(
    code: str, request: Request, user: CurrentUser, session: DbSession
) -> Response:
    await service.unmark_visited(session, user, code, today(request.app.state.settings))
    return Response(status_code=204)
