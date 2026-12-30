from typing import Annotated

from fastapi import APIRouter, Depends, Query, Response

from app.core import rate_limit
from app.core.db import DbSession
from app.core.deps import CurrentUser, TripAccess, require_trip_role
from app.core.terms import require_terms
from app.modules.itinerary import service
from app.modules.itinerary.schemas import ChangesOut, ItemCreate, ItemOut, ItemUpdate, Since
from app.modules.media.storage import Storage

router = APIRouter(prefix="/trips/{trip_id}", tags=["itinerary"])

Viewer = Annotated[TripAccess, Depends(require_trip_role("viewer"))]
Editor = Annotated[TripAccess, Depends(require_trip_role("editor"))]


@router.get("/items")
async def list_items(access: Viewer, session: DbSession) -> list[ItemOut]:
    return await service.list_items(session, access)


@router.post("/items", status_code=201, dependencies=[Depends(require_terms)])
async def create_item(
    body: ItemCreate, access: Editor, user: CurrentUser, session: DbSession
) -> ItemOut:
    await rate_limit.hit(session, f"item_write:user:{user.id}", limit=600, window_seconds=3600)
    return await service.create_item(session, access, user, body)


@router.patch("/items/{item_id}", dependencies=[Depends(require_terms)])
async def update_item(
    item_id: str, body: ItemUpdate, access: Editor, session: DbSession
) -> ItemOut:
    return await service.update_item(session, access, item_id, body)


@router.delete("/items/{item_id}", status_code=204)
async def delete_item(item_id: str, access: Editor, session: DbSession) -> Response:
    await service.delete_item(session, access, item_id)
    return Response(status_code=204)


@router.get("/changes")
async def changes(
    since: Annotated[Since, Query()], access: Viewer, session: DbSession, storage: Storage
) -> ChangesOut:
    return await service.changes(session, storage, access, since)
