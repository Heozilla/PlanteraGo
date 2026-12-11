"""Provinces (34 seeded rows) and visited provinces.

Revision ID: 0004
Revises: 0003
"""

import json
from collections.abc import Sequence
from pathlib import Path

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

revision: str = "0004"
down_revision: str | None = "0003"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

PROVINCES_JSON = Path(__file__).resolve().parents[2] / "app" / "data" / "provinces.json"


def upgrade() -> None:
    provinces = op.create_table(
        "provinces",
        sa.Column("code", sa.String(2), nullable=False),
        sa.Column("name", sa.String(80), nullable=False),
        sa.Column("slug", sa.String(40), nullable=False),
        sa.PrimaryKeyConstraint("code", name="pk_provinces"),
        sa.UniqueConstraint("slug", name="uq_provinces_slug"),
    )
    rows = json.loads(PROVINCES_JSON.read_text(encoding="utf-8"))
    op.bulk_insert(provinces, [{k: r[k] for k in ("code", "name", "slug")} for r in rows])

    op.create_table(
        "visited_provinces",
        sa.Column("user_id", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("province_code", sa.String(2), nullable=False),
        sa.Column("source", sa.String(10), nullable=False),
        sa.Column("trip_id", postgresql.UUID(as_uuid=True)),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.PrimaryKeyConstraint("user_id", "province_code", name="pk_visited_provinces"),
        sa.ForeignKeyConstraint(
            ["user_id"],
            ["users.id"],
            name="fk_visited_provinces_user_id_users",
            ondelete="CASCADE",
        ),
        sa.ForeignKeyConstraint(
            ["province_code"],
            ["provinces.code"],
            name="fk_visited_provinces_province_code_provinces",
        ),
        sa.CheckConstraint("source IN ('manual', 'trip')", name="ck_visited_provinces_source"),
    )


def downgrade() -> None:
    op.drop_table("visited_provinces")
    op.drop_table("provinces")
