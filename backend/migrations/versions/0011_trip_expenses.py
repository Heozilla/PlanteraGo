"""Shared trip budget and expense log.

Revision ID: 0011
Revises: 0010
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects.postgresql import UUID

revision: str = "0011"
down_revision: str | None = "0010"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column("trips", sa.Column("budget_vnd", sa.BigInteger(), nullable=True))
    op.create_check_constraint(
        "ck_trips_budget_vnd",
        "trips",
        "budget_vnd IS NULL OR (budget_vnd >= 0 AND budget_vnd <= 1000000000000)",
    )
    op.create_table(
        "expenses",
        sa.Column("id", UUID(as_uuid=True), primary_key=True),
        sa.Column(
            "trip_id",
            UUID(as_uuid=True),
            sa.ForeignKey("trips.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("title", sa.String(120), nullable=False),
        sa.Column("amount_vnd", sa.BigInteger(), nullable=False),
        sa.Column("spent_on", sa.Date(), nullable=False),
        sa.Column("created_by", UUID(as_uuid=True), sa.ForeignKey("users.id", ondelete="SET NULL")),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.CheckConstraint(
            "amount_vnd > 0 AND amount_vnd <= 1000000000000",
            name="ck_expenses_amount_vnd",
        ),
    )
    op.create_index("ix_expenses_trip_id", "expenses", ["trip_id"])


def downgrade() -> None:
    op.drop_index("ix_expenses_trip_id", table_name="expenses")
    op.drop_table("expenses")
    op.drop_constraint("ck_trips_budget_vnd", "trips", type_="check")
    op.drop_column("trips", "budget_vnd")
