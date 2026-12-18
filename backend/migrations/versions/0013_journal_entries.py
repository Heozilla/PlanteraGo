"""Trip journal: memories with text and photos, optionally tied to an itinerary item.

Revision ID: 0013
Revises: 0012
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects.postgresql import JSONB, UUID

revision: str = "0013"
down_revision: str | None = "0012"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column(
        "trips",
        sa.Column(
            "journal_changed_at",
            sa.DateTime(timezone=True),
            server_default=sa.func.now(),
            nullable=False,
        ),
    )
    op.create_table(
        "journal_entries",
        sa.Column("id", UUID(as_uuid=True), primary_key=True),
        sa.Column(
            "trip_id",
            UUID(as_uuid=True),
            sa.ForeignKey("trips.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("author_id", UUID(as_uuid=True), sa.ForeignKey("users.id", ondelete="SET NULL")),
        sa.Column("day", sa.Date(), nullable=False),
        sa.Column(
            "item_id",
            UUID(as_uuid=True),
            sa.ForeignKey("itinerary_items.id", ondelete="SET NULL"),
        ),
        sa.Column("place_name", sa.String(120)),
        sa.Column("text", sa.Text(), nullable=False, server_default=""),
        sa.Column("photo_keys", JSONB(), nullable=False, server_default="[]"),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
    )
    op.create_index("ix_journal_entries_trip_id", "journal_entries", ["trip_id"])
    op.create_index("ix_journal_entries_author_id", "journal_entries", ["author_id"])


def downgrade() -> None:
    op.drop_index("ix_journal_entries_author_id", table_name="journal_entries")
    op.drop_index("ix_journal_entries_trip_id", table_name="journal_entries")
    op.drop_table("journal_entries")
    op.drop_column("trips", "journal_changed_at")
