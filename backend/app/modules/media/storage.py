"""Image storage behind a small port: Cloudflare R2 (S3 API) or an in-memory fake.

The app uploads straight to storage with a presigned PUT URL; the backend only signs URLs,
checks that a key belongs to the caller, and deletes files it no longer references.
"""

import asyncio
import logging
import re
import uuid
from collections.abc import Iterable
from typing import Annotated, Literal, Protocol

import boto3
from botocore.config import Config
from fastapi import Depends, Request
from sqlalchemy import delete, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.models import JournalEntry, PendingMediaDelete, Trip, User

logger = logging.getLogger(__name__)

Purpose = Literal["avatar", "trip_cover", "journal"]

PREFIXES: dict[str, str] = {"avatar": "avatars", "trip_cover": "covers", "journal": "journal"}
EXTENSIONS = {"image/jpeg": "jpg", "image/png": "png", "image/webp": "webp"}
MAX_UPLOAD_BYTES = 2_000_000
UPLOAD_URL_SECONDS = 600

_FILE_NAME = re.compile(r"[A-Za-z0-9_-]+\.(jpg|png|webp)")


class InvalidMediaKey(ValueError):
    """The key is not a file this user uploaded for this purpose."""


class ObjectStorage(Protocol):
    def presign_put(
        self, key: str, content_type: str, max_bytes: int, expires_s: int = UPLOAD_URL_SECONDS
    ) -> str: ...

    def public_url(self, key: str) -> str: ...

    async def delete(self, key: str) -> None: ...


def new_key(purpose: Purpose, user_id: uuid.UUID, content_type: str) -> str:
    return f"{PREFIXES[purpose]}/{user_id}/{uuid.uuid4()}.{EXTENSIONS[content_type]}"


def require_owned_key(key: str, purpose: Purpose, user_id: uuid.UUID) -> None:
    """Accept only `<prefix>/<user_id>/<file>.<ext>`, i.e. a key issued to this user."""
    prefix, _, rest = key.partition("/")
    owner, _, file_name = rest.partition("/")
    if prefix != PREFIXES[purpose] or owner != str(user_id) or not _FILE_NAME.fullmatch(file_name):
        raise InvalidMediaKey(key)


class R2Storage:
    def __init__(
        self,
        account_id: str,
        access_key_id: str,
        secret_access_key: str,
        bucket: str,
        public_base_url: str,
    ) -> None:
        self._bucket = bucket
        self._public_base = public_base_url.rstrip("/")
        self._client = boto3.client(
            "s3",
            endpoint_url=f"https://{account_id}.r2.cloudflarestorage.com",
            aws_access_key_id=access_key_id,
            aws_secret_access_key=secret_access_key,
            region_name="auto",
            config=Config(signature_version="s3v4", s3={"addressing_style": "path"}),
        )

    def presign_put(
        self, key: str, content_type: str, max_bytes: int, expires_s: int = UPLOAD_URL_SECONDS
    ) -> str:
        # Content-Type and Content-Length are signed: the upload must match them exactly.
        return self._client.generate_presigned_url(
            "put_object",
            Params={
                "Bucket": self._bucket,
                "Key": key,
                "ContentType": content_type,
                "ContentLength": max_bytes,
            },
            ExpiresIn=expires_s,
        )

    def public_url(self, key: str) -> str:
        return f"{self._public_base}/{key}"

    async def delete(self, key: str) -> None:
        await asyncio.to_thread(self._client.delete_object, Bucket=self._bucket, Key=key)


class FakeStorage:
    """Dev/test: signs nothing and stores nothing, but records what was asked."""

    def __init__(self, public_base_url: str) -> None:
        self._public_base = public_base_url.rstrip("/")
        self.presigned: list[tuple[str, str, int, int]] = []
        self.deleted: list[str] = []

    def presign_put(
        self, key: str, content_type: str, max_bytes: int, expires_s: int = UPLOAD_URL_SECONDS
    ) -> str:
        self.presigned.append((key, content_type, max_bytes, expires_s))
        return f"{self._public_base}/{key}?fake-upload=1"

    def public_url(self, key: str) -> str:
        return f"{self._public_base}/{key}"

    async def delete(self, key: str) -> None:
        self.deleted.append(key)


def build_storage(settings: Settings) -> ObjectStorage:
    if settings.storage_provider == "r2":
        # Settings validation already requires every R2_* value for this provider.
        secret = settings.r2_secret_access_key
        if not (
            settings.r2_account_id
            and settings.r2_access_key_id
            and secret
            and settings.r2_bucket
            and settings.r2_public_base_url
        ):
            raise ValueError("all R2_* settings are required when STORAGE_PROVIDER=r2")
        return R2Storage(
            settings.r2_account_id,
            settings.r2_access_key_id,
            secret.get_secret_value(),
            settings.r2_bucket,
            settings.r2_public_base_url,
        )
    return FakeStorage(f"{settings.public_web_url}/fake-media")


def get_storage(request: Request) -> ObjectStorage:
    """One storage client per app, built on first use. Overridden in tests."""
    state = request.app.state
    storage = getattr(state, "storage", None)
    if storage is None:
        storage = state.storage = build_storage(state.settings)
    return storage


Storage = Annotated[ObjectStorage, Depends(get_storage)]


def media_url(storage: ObjectStorage, key: str | None) -> str | None:
    return storage.public_url(key) if key else None


async def retry_delete(session: AsyncSession, storage: ObjectStorage, key: str) -> None:
    # A cover can be reused after transfer. Never remove a file still referenced.
    used = await session.scalar(
        select(
            select(Trip).where(Trip.cover_key == key).exists()
            | select(User).where(User.avatar_key == key).exists()
            | select(JournalEntry).where(JournalEntry.photo_keys.contains([key])).exists()
        )
    )
    if not used:
        await storage.delete(key)
    await session.execute(delete(PendingMediaDelete).where(PendingMediaDelete.key == key))
    await session.commit()


async def commit_with_media_deletes(
    session: AsyncSession,
    storage: ObjectStorage,
    unused_keys: Iterable[str] = (),
    *,
    covers: Iterable[str] = (),
) -> None:
    """Queue deletion candidates with the data change before touching object storage.

    A cancelled request or a stopped worker must leave the entire outstanding batch
    recoverable by cleanup. Deleting an already absent R2 object is idempotent.
    """
    covers = set(covers)
    keys = sorted(set(unused_keys) | covers)
    if keys:
        await session.execute(
            insert(PendingMediaDelete).on_conflict_do_nothing(), [{"key": k} for k in keys]
        )
    await session.commit()

    # Concurrent edits of two trips can each see the other's old cover before commit.
    # Check after commit, and release the connection before waiting on storage.
    if covers:
        retained = set(
            await session.scalars(select(Trip.cover_key).where(Trip.cover_key.in_(covers)))
        )
        if retained:
            await session.execute(
                delete(PendingMediaDelete).where(PendingMediaDelete.key.in_(retained))
            )
            keys = [key for key in keys if key not in retained]
        await session.commit()

    removed = []
    for key in keys:
        try:
            await storage.delete(key)
        except Exception:
            logger.warning("Media removal failed, queued for retry")
        else:
            removed.append(key)
    if removed:
        await session.execute(delete(PendingMediaDelete).where(PendingMediaDelete.key.in_(removed)))
        await session.commit()
