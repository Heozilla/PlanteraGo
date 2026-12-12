"""Daily per-user quotas on paid Google APIs (spec 6.10). Only real upstream calls count."""

import uuid
from datetime import date
from typing import Literal

from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import AppError
from app.models import UsageCounter

QuotaKind = Literal["places", "routes", "photos"]
QUOTA_MESSAGE = "Hôm nay bạn đã tìm quá nhiều, thử lại ngày mai"


async def consume_quota(
    session: AsyncSession, user_id: uuid.UUID, kind: QuotaKind, limit: int, today: date
) -> None:
    """Count one call for today (Vietnam date); raise 429 `daily_quota_exceeded` past `limit`.

    Committed at once so the count holds even if the upstream call then fails.
    """
    stmt = (
        insert(UsageCounter)
        .values(user_id=user_id, day=today, kind=kind, count=1)
        .on_conflict_do_update(
            index_elements=[UsageCounter.user_id, UsageCounter.day, UsageCounter.kind],
            set_={"count": UsageCounter.count + 1},
        )
        .returning(UsageCounter.count)
    )
    count = (await session.execute(stmt)).scalar_one()
    await session.commit()
    if count > limit:
        raise AppError("daily_quota_exceeded", QUOTA_MESSAGE, 429)
