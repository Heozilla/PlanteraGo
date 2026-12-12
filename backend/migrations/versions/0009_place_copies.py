"""Places become per-trip/per-item copies: google_place_id is no longer unique.

Revision ID: 0009
Revises: 0008
"""

from collections.abc import Sequence

from alembic import op

revision: str = "0009"
down_revision: str | None = "0008"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.drop_constraint("uq_places_google_place_id", "places", type_="unique")
    op.create_index("ix_places_google_place_id", "places", ["google_place_id"])


def downgrade() -> None:
    # Fails if copies of the same Google place exist by then, rather than deleting data.
    op.drop_index("ix_places_google_place_id", table_name="places")
    op.create_unique_constraint("uq_places_google_place_id", "places", ["google_place_id"])
