"""Test data builders that write straight to the database."""

import uuid
from datetime import UTC, datetime

from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import hash_password
from app.core.terms import TERMS_VERSION
from app.models import TripMember, User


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
        accepted_terms_version=TERMS_VERSION,
        terms_accepted_at=datetime.now(UTC),
    )
    session.add(user)
    await session.commit()
    return user


async def add_member(
    session: AsyncSession, trip_id: uuid.UUID, user: User, role: str = "viewer"
) -> None:
    """Put a user straight into a trip (invites arrive in Task 8)."""
    session.add(TripMember(trip_id=trip_id, user_id=user.id, role=role))
    await session.commit()
