"""Provider place ids as text: VIETMAP ref ids are longer than 255 characters.

Revision ID: 0009
Revises: 0008
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "0009"
down_revision: str | None = "0008"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.alter_column("places", "google_place_id", type_=sa.Text(), existing_type=sa.String(255))


def downgrade() -> None:
    op.alter_column("places", "google_place_id", type_=sa.String(255), existing_type=sa.Text())
