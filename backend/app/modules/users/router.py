from fastapi import APIRouter, Request, Response

from app.core.db import DbSession
from app.core.deps import CurrentUser
from app.modules.media.storage import Storage, media_url
from app.modules.trips.service import today
from app.modules.users import service
from app.modules.users.schemas import Me, MeUpdate, ProvinceOut, VisitedOut, to_me

router = APIRouter(tags=["users"])


@router.get("/me")
async def get_me(user: CurrentUser, storage: Storage) -> Me:
    return to_me(user, media_url(storage, user.avatar_key))


@router.patch("/me")
async def update_me(body: MeUpdate, user: CurrentUser, session: DbSession, storage: Storage) -> Me:
    await service.update_me(session, storage, user, body)
    return to_me(user, media_url(storage, user.avatar_key))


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
