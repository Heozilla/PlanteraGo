"""All ORM models live here (one module, as in HotelManageApp) so Alembic sees one metadata."""

from app.core.db import Base, TimestampMixin

__all__ = ["Base", "TimestampMixin"]
