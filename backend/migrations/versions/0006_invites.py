"""Trip invites; track when a trip's member list last changed.

Revision ID: 0006
Revises: 0005
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

revision: str = "0006"
down_revision: str | None = "0005"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column(
        "trips",
        sa.Column(
            "members_changed_at",
            sa.DateTime(timezone=True),
            server_default=sa.func.now(),
            nullable=False,
        ),
    )
    op.create_table(
        "trip_invites",
        sa.Column("id", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("trip_id", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("created_by", postgresql.UUID(as_uuid=True)),
        sa.Column("role", sa.String(10), nullable=False),
        sa.Column("room_code", sa.String(6), nullable=False),
        sa.Column("link_token_hash", sa.String(64), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("revoked_at", sa.DateTime(timezone=True)),
        sa.Column("use_count", sa.Integer(), nullable=False, server_default="0"),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.PrimaryKeyConstraint("id", name="pk_trip_invites"),
        sa.ForeignKeyConstraint(
            ["trip_id"], ["trips.id"], name="fk_trip_invites_trip_id_trips", ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["created_by"],
            ["users.id"],
            name="fk_trip_invites_created_by_users",
            ondelete="SET NULL",
        ),
        sa.UniqueConstraint("room_code", name="uq_trip_invites_room_code"),
        sa.UniqueConstraint("link_token_hash", name="uq_trip_invites_link_token_hash"),
        sa.CheckConstraint("role IN ('editor', 'viewer')", name="ck_trip_invites_role"),
    )
    op.create_index("ix_trip_invites_trip_id", "trip_invites", ["trip_id"])


def downgrade() -> None:
    op.drop_table("trip_invites")
    op.drop_column("trips", "members_changed_at")
