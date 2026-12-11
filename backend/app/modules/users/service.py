"""Profile and visited provinces."""

from sqlalchemy import delete, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import AppError
from app.models import Province, User, VisitedProvince
from app.modules.media.storage import (
    InvalidMediaKey,
    ObjectStorage,
    delete_quietly,
    require_owned_key,
)
from app.modules.users.schemas import MeUpdate


def invalid_media_key() -> AppError:
    return AppError("invalid_media_key", "Ảnh không hợp lệ, vui lòng tải ảnh lên lại", 400)


async def update_me(
    session: AsyncSession, storage: ObjectStorage, user: User, body: MeUpdate
) -> None:
    fields = body.model_fields_set
    if "display_name" in fields:
        if body.display_name is None:
            raise AppError("validation_error", "Tên hiển thị không được để trống", 422)
        user.display_name = body.display_name
    old_avatar = user.avatar_key
    if "avatar_key" in fields:
        if body.avatar_key is not None:
            try:
                require_owned_key(body.avatar_key, "avatar", user.id)
            except InvalidMediaKey as exc:
                raise invalid_media_key() from exc
        user.avatar_key = body.avatar_key
    await session.commit()
    if old_avatar and old_avatar != user.avatar_key:
        await delete_quietly(storage, old_avatar)


async def list_provinces(session: AsyncSession) -> list[Province]:
    return list(await session.scalars(select(Province).order_by(Province.code)))


async def list_visited(session: AsyncSession, user: User) -> list[VisitedProvince]:
    return list(
        await session.scalars(
            select(VisitedProvince)
            .where(VisitedProvince.user_id == user.id)
            .order_by(VisitedProvince.province_code)
        )
    )


async def _require_province(session: AsyncSession, code: str) -> None:
    if await session.get(Province, code) is None:
        raise AppError("province_not_found", "Không tìm thấy tỉnh/thành này", 404)


async def mark_visited(session: AsyncSession, user: User, code: str) -> None:
    """Idempotent; a row added automatically from a trip stays as it is."""
    await _require_province(session, code)
    await session.execute(
        insert(VisitedProvince)
        .values(user_id=user.id, province_code=code, source="manual")
        .on_conflict_do_nothing(index_elements=["user_id", "province_code"])
    )
    await session.commit()


async def unmark_visited(session: AsyncSession, user: User, code: str) -> None:
    await _require_province(session, code)
    await session.execute(
        delete(VisitedProvince).where(
            VisitedProvince.user_id == user.id, VisitedProvince.province_code == code
        )
    )
    await session.commit()
