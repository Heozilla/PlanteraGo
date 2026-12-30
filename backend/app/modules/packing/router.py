from typing import Annotated

from fastapi import APIRouter, Depends, Response

from app.core import rate_limit
from app.core.db import DbSession
from app.core.deps import CurrentUser, TripAccess, require_trip_role
from app.core.terms import require_terms
from app.modules.packing import service
from app.modules.packing.schemas import PackingCreate, PackingOut, PackingUpdate

router = APIRouter(prefix="/trips/{trip_id}/packing", tags=["packing"])

Viewer = Annotated[TripAccess, Depends(require_trip_role("viewer"))]
Editor = Annotated[TripAccess, Depends(require_trip_role("editor"))]


@router.get("")
async def list_packing(access: Viewer, session: DbSession) -> list[PackingOut]:
    return await service.list_items(session, access)


@router.post("", status_code=201, dependencies=[Depends(require_terms)])
async def add_packing(
    body: PackingCreate, access: Editor, user: CurrentUser, session: DbSession
) -> PackingOut:
    await rate_limit.hit(session, f"packing_write:user:{user.id}", limit=600, window_seconds=3600)
    return await service.create_item(session, access, user, body)


@router.patch("/{item_id}", dependencies=[Depends(require_terms)])
async def update_packing(
    item_id: str, body: PackingUpdate, access: Editor, user: CurrentUser, session: DbSession
) -> PackingOut:
    return await service.update_item(session, access, user, item_id, body)


@router.delete("/{item_id}", status_code=204)
async def delete_packing(item_id: str, access: Editor, session: DbSession) -> Response:
    await service.delete_item(session, access, item_id)
    return Response(status_code=204)
