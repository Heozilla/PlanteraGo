"""Private reports. Keep a fingerprint instead of copying text, images or invite secrets."""

import hashlib
import json
import uuid
from datetime import UTC, datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import AppError
from app.models import (
    ContentReport,
    Expense,
    ItineraryItem,
    JournalEntry,
    PackingItem,
    Place,
    Trip,
    TripInvite,
    TripMember,
    User,
)


class Reason(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    reason: Literal[
        "harassment",
        "hate",
        "sexual",
        "child_safety",
        "violence",
        "privacy",
        "spam",
        "copyright",
        "other",
    ]
    details: str = Field(default="", max_length=500, pattern=r"^[^\x00]*$")


class ReportIn(Reason):
    kind: Literal["trip", "member", "journal", "item", "packing", "expense"]
    target_id: uuid.UUID
    photo_key: str | None = Field(default=None, max_length=255)


async def content(session: AsyncSession, trip: Trip, kind: str, target: uuid.UUID) -> dict | None:
    if kind == "trip" and target == trip.id:
        place = (
            await session.get(Place, trip.destination_place_id)
            if trip.destination_place_id
            else None
        )
        return dict(
            name=trip.name,
            cover=trip.cover_key,
            destination=place.name if place else None,
            address=place.address if place else None,
            place_id=trip.destination_place_id,
        )
    if kind == "member":
        user = await session.get(User, target, with_for_update=True)
        if user:
            return dict(name=user.display_name, avatar=user.avatar_key, subject=user.id)
    if kind == "invite":
        invite = await session.get(TripInvite, target, with_for_update=True)
        if (
            invite
            and invite.trip_id == trip.id
            and not invite.revoked_at
            and invite.expires_at > datetime.now(UTC)
        ):
            owner = await session.get(User, trip.owner_id)
            return dict(name=trip.name, owner=owner.display_name, subject=invite.created_by)
    if kind == "journal":
        entry = await session.get(JournalEntry, target, with_for_update=True)
        if entry and entry.trip_id == trip.id:
            return dict(
                text=entry.text,
                place=entry.place_name,
                photos=entry.photo_keys,
                subject=entry.author_id,
            )
    if kind == "item":
        item = await session.get(ItineraryItem, target, with_for_update=True)
        if item and item.trip_id == trip.id and item.deleted_at is None:
            place = await session.get(Place, item.place_id) if item.place_id else None
            return dict(
                title=item.title,
                note=item.note,
                place=place.name if place else None,
                address=place.address if place else None,
                place_id=item.place_id,
            )
    if kind in ("packing", "expense"):
        row = await session.get(
            PackingItem if kind == "packing" else Expense, target, with_for_update=True
        )
        if row and row.trip_id == trip.id:
            return dict(title=row.title)
    return None


def fingerprint(data: dict, photo_index: int | None) -> str:
    return hashlib.sha256(
        json.dumps([data, photo_index], sort_keys=True, default=str).encode()
    ).hexdigest()


async def submit(
    session: AsyncSession,
    reporter: User,
    trip: Trip,
    body: Reason,
    kind: str,
    target: uuid.UUID,
    photo_key: str | None = None,
) -> None:
    missing = AppError("content_not_found", "Nội dung không còn khả dụng. Hãy tải lại.", 404)
    if kind == "member" and not await session.get(TripMember, (trip.id, target)):
        raise missing
    data = await content(session, trip, kind, target)
    if not data:
        raise missing
    if kind in ("journal", "member") and data.get("subject") == reporter.id:
        raise AppError("own_content", "Bạn không thể báo cáo chính mình.", 422)
    index = None
    if photo_key is not None:
        if photo_key not in data.get("photos", []):
            raise missing
        index = data["photos"].index(photo_key)
    # Edits to shared items cannot reliably be attributed to the original creator.
    await session.execute(
        insert(ContentReport)
        .values(
            reporter_id=reporter.id,
            trip_id=trip.id,
            kind=kind,
            target_id=target,
            subject_id=data.get("subject"),
            revision=fingerprint(data, index),
            photo_index=index,
            reason=body.reason,
            details=body.details,
        )
        .on_conflict_do_nothing()
    )
    await session.commit()
