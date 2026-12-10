"""Fixed-window rate limiter stored in PostgreSQL (shared by every worker, survives restarts).

Keys are opaque strings such as "login:ip:<ip>" or "forgot:email:<sha256>"; callers hash personal
data (emails) before building a key.
"""

from datetime import UTC, datetime, timedelta

from sqlalchemy import case
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import AppError
from app.models import RateLimitBucket

RATE_LIMITED_MESSAGE = "Bạn thao tác quá nhanh, vui lòng thử lại sau"


async def hit(
    session: AsyncSession,
    key: str,
    *,
    limit: int,
    window_seconds: int,
    message: str = RATE_LIMITED_MESSAGE,
) -> None:
    """Count one event for `key`; raise 429 `rate_limited` once `limit` is exceeded in the window.

    The counter is committed immediately so a failing request still counts.
    """
    now = datetime.now(UTC)
    expired = RateLimitBucket.window_start <= now - timedelta(seconds=window_seconds)
    stmt = (
        insert(RateLimitBucket)
        .values(key=key, window_start=now, count=1)
        .on_conflict_do_update(
            index_elements=[RateLimitBucket.key],
            set_={
                "count": case((expired, 1), else_=RateLimitBucket.count + 1),
                "window_start": case((expired, now), else_=RateLimitBucket.window_start),
            },
        )
        .returning(RateLimitBucket.count, RateLimitBucket.window_start)
    )
    row = (await session.execute(stmt)).one()
    await session.commit()
    count, window_start = row
    if count > limit:
        retry = window_start + timedelta(seconds=window_seconds) - now
        raise AppError(
            "rate_limited",
            message,
            429,
            headers={"Retry-After": str(max(1, int(retry.total_seconds() + 0.999)))},
        )
