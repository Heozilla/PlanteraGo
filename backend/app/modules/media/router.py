from datetime import timedelta
from typing import Annotated

from fastapi import APIRouter, Depends, Response
from pydantic import BaseModel, Field
from sqlalchemy import func

from app.core import rate_limit
from app.core.db import DbSession
from app.core.deps import CurrentUser
from app.core.errors import AppError
from app.core.terms import require_terms
from app.models import PendingMediaUpload
from app.modules.journal import service as journal_service
from app.modules.media.storage import (
    EXTENSIONS,
    MAX_UPLOAD_BYTES,
    Purpose,
    Storage,
    new_key,
)

router = APIRouter(prefix="/media", tags=["media"])


class UploadUrlIn(BaseModel):
    purpose: Purpose
    content_type: Annotated[str, Field(max_length=100)]
    size: Annotated[int, Field(gt=0)]


class UploadUrlOut(BaseModel):
    upload_url: str
    key: str
    public_url: str


@router.post("/upload-url", dependencies=[Depends(require_terms)])
async def upload_url(
    body: UploadUrlIn, user: CurrentUser, session: DbSession, storage: Storage
) -> UploadUrlOut:
    await rate_limit.hit(session, f"upload_url:user:{user.id}", limit=120, window_seconds=60 * 60)
    if body.content_type not in EXTENSIONS:
        raise AppError("unsupported_media_type", "Chỉ hỗ trợ ảnh JPEG, PNG hoặc WebP", 400)
    if body.size > MAX_UPLOAD_BYTES:
        raise AppError("file_too_large", "Ảnh quá lớn, tối đa 2 MB", 400)
    key = new_key(body.purpose, user.id, body.content_type)
    # Allow a full day for the PUT (signed for 10 minutes) and subsequent save retries.
    session.add(PendingMediaUpload(key=key, check_after=func.now() + timedelta(days=1)))
    result = UploadUrlOut(
        upload_url=storage.presign_put(key, body.content_type, body.size),
        key=key,
        public_url=storage.public_url(key),
    )
    await session.commit()
    return result


class DiscardIn(BaseModel):
    keys: Annotated[list[Annotated[str, Field(max_length=255)]], Field(max_length=20)]


@router.post("/discard", status_code=204)
async def discard(
    body: DiscardIn, user: CurrentUser, session: DbSession, storage: Storage
) -> Response:
    """Photos uploaded for a journal post that was then abandoned: delete them if unused."""
    await rate_limit.hit(session, f"media_discard:user:{user.id}", limit=120, window_seconds=3600)
    await journal_service.discard_unused_photos(session, storage, user, body.keys)
    return Response(status_code=204)
