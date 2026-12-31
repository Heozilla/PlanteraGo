from typing import Annotated

from fastapi import APIRouter, Depends, Response

from app.core import rate_limit
from app.core.db import DbSession
from app.core.deps import CurrentUser, TripAccess, require_trip_role
from app.core.terms import require_terms
from app.modules.journal import service
from app.modules.journal.schemas import JournalCreate, JournalOut, JournalUpdate
from app.modules.media.storage import Storage

router = APIRouter(prefix="/trips/{trip_id}/journal", tags=["journal"])

Viewer = Annotated[TripAccess, Depends(require_trip_role("viewer"))]
Editor = Annotated[TripAccess, Depends(require_trip_role("editor"))]


@router.get("")
async def list_journal(access: Viewer, session: DbSession, storage: Storage) -> list[JournalOut]:
    return await service.list_entries(session, storage, access)


@router.post("", status_code=201, dependencies=[Depends(require_terms)])
async def add_entry(
    body: JournalCreate, access: Editor, user: CurrentUser, session: DbSession, storage: Storage
) -> JournalOut:
    await rate_limit.hit(session, f"journal_write:user:{user.id}", limit=300, window_seconds=3600)
    return await service.create_entry(session, storage, access, user, body)


@router.patch("/{entry_id}", dependencies=[Depends(require_terms)])
async def update_entry(
    entry_id: str,
    body: JournalUpdate,
    access: Viewer,
    user: CurrentUser,
    session: DbSession,
    storage: Storage,
) -> JournalOut:
    await rate_limit.hit(session, f"journal_write:user:{user.id}", limit=300, window_seconds=3600)
    return await service.update_entry(session, storage, access, user, entry_id, body)


@router.delete("/{entry_id}", status_code=204)
async def delete_entry(
    entry_id: str, access: Viewer, user: CurrentUser, session: DbSession, storage: Storage
) -> Response:
    await service.delete_entry(session, storage, access, user, entry_id)
    return Response(status_code=204)
