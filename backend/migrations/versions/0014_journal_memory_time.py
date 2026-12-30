"""Store the time of the memory separately from the posting timestamp."""

import sqlalchemy as sa
from alembic import op

revision = "0014"
down_revision = "0013"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("journal_entries", sa.Column("memory_time", sa.Time()))
    op.execute(
        "UPDATE journal_entries SET memory_time = "
        "date_trunc('minute', created_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::time"
    )
    # Older app versions and the previous API omit the time on insert.
    op.alter_column(
        "journal_entries",
        "memory_time",
        nullable=False,
        server_default=sa.text("date_trunc('minute', now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::time"),
    )


def downgrade() -> None:
    op.drop_column("journal_entries", "memory_time")
