from typing import Annotated

from fastapi import APIRouter
from pydantic import BaseModel, Field

from app.core import rate_limit
from app.core.db import DbSession
from app.core.deps import CurrentUser
from app.core.errors import AppError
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


@router.post("/upload-url")
async def upload_url(
    body: UploadUrlIn, user: CurrentUser, session: DbSession, storage: Storage
) -> UploadUrlOut:
    await rate_limit.hit(session, f"upload_url:user:{user.id}", limit=30, window_seconds=60 * 60)
    if body.content_type not in EXTENSIONS:
        raise AppError("unsupported_media_type", "Chỉ hỗ trợ ảnh JPEG, PNG hoặc WebP", 400)
    if body.size > MAX_UPLOAD_BYTES:
        raise AppError("file_too_large", "Ảnh quá lớn, tối đa 2 MB", 400)
    key = new_key(body.purpose, user.id, body.content_type)
    return UploadUrlOut(
        upload_url=storage.presign_put(key, body.content_type, body.size),
        key=key,
        public_url=storage.public_url(key),
    )
