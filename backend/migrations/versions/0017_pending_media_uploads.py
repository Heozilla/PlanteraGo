"""Track direct uploads until the image is attached or expires."""

import sqlalchemy as sa
from alembic import op

revision = "0017"
down_revision = "0016"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "pending_media_uploads",
        sa.Column("key", sa.String(255), primary_key=True),
        sa.Column("check_after", sa.DateTime(timezone=True), nullable=False),
    )


def downgrade() -> None:
    op.drop_table("pending_media_uploads")
