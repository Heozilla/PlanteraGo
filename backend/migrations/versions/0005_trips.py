"""Places, trips and trip members; link visited provinces to trips.

Revision ID: 0005
Revises: 0004
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

revision: str = "0005"
down_revision: str | None = "0004"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        "places",
        sa.Column("id", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("google_place_id", sa.String(255)),
        sa.Column("name", sa.String(200), nullable=False),
        sa.Column("address", sa.Text()),
        sa.Column("lat", sa.Float(), nullable=False),
        sa.Column("lng", sa.Float(), nullable=False),
        sa.Column("primary_type", sa.String(80)),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.PrimaryKeyConstraint("id", name="pk_places"),
        sa.UniqueConstraint("google_place_id", name="uq_places_google_place_id"),
    )
    op.create_table(
        "trips",
        sa.Column("id", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("owner_id", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("name", sa.String(80), nullable=False),
        sa.Column("province_code", sa.String(2), nullable=False),
        sa.Column("destination_place_id", postgresql.UUID(as_uuid=True)),
        sa.Column("start_date", sa.Date(), nullable=False),
        sa.Column("end_date", sa.Date(), nullable=False),
        sa.Column("cover_key", sa.String(255)),
        sa.Column("version", sa.Integer(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True)),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.PrimaryKeyConstraint("id", name="pk_trips"),
        sa.ForeignKeyConstraint(["owner_id"], ["users.id"], name="fk_trips_owner_id_users"),
        sa.ForeignKeyConstraint(
            ["province_code"], ["provinces.code"], name="fk_trips_province_code_provinces"
        ),
        sa.ForeignKeyConstraint(
            ["destination_place_id"],
            ["places.id"],
            name="fk_trips_destination_place_id_places",
        ),
    )
    op.create_index("ix_trips_owner_id", "trips", ["owner_id"])
    op.create_table(
        "trip_members",
        sa.Column("trip_id", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("user_id", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("role", sa.String(10), nullable=False),
        sa.Column(
            "joined_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.PrimaryKeyConstraint("trip_id", "user_id", name="pk_trip_members"),
        sa.ForeignKeyConstraint(
            ["trip_id"], ["trips.id"], name="fk_trip_members_trip_id_trips", ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["user_id"], ["users.id"], name="fk_trip_members_user_id_users", ondelete="CASCADE"
        ),
        sa.CheckConstraint("role IN ('owner', 'editor', 'viewer')", name="ck_trip_members_role"),
    )
    op.create_index("ix_trip_members_user_id", "trip_members", ["user_id"])
    op.create_foreign_key(
        "fk_visited_provinces_trip_id_trips",
        "visited_provinces",
        "trips",
        ["trip_id"],
        ["id"],
        ondelete="SET NULL",
    )


def downgrade() -> None:
    op.drop_constraint(
        "fk_visited_provinces_trip_id_trips", "visited_provinces", type_="foreignkey"
    )
    op.drop_table("trip_members")
    op.drop_table("trips")
    op.drop_table("places")
