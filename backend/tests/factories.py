"""Test data builders that write straight to the database."""

import uuid

from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import hash_password
from app.models import User


async def make_user(
    session: AsyncSession,
    *,
    email: str | None = None,
    password: str | None = "matkhau123",
    google_sub: str | None = None,
    display_name: str = "Người dùng thử",
) -> User:
    user = User(
        email=email or f"user-{uuid.uuid4().hex[:8]}@example.com",
        password_hash=hash_password(password) if password else None,
        google_sub=google_sub,
        display_name=display_name,
    )
    session.add(user)
    await session.commit()
    return user
