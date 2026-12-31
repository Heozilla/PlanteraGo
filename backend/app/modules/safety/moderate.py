"""Operator-only CLI. Requires direct database credentials, never exposed via HTTP."""

import argparse
import asyncio
import uuid
from datetime import UTC, datetime, timedelta

from sqlalchemy import delete, func, select, update
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import load_settings
from app.core.db import create_engine, create_sessionmaker
from app.models import (
    ContentReport,
    Expense,
    ItineraryItem,
    JournalEntry,
    PackingItem,
    PendingMediaDelete,
    PendingMediaUpload,
    Trip,
    TripInvite,
    TripMember,
    User,
)
from app.modules.media.storage import ObjectStorage, build_storage, retry_delete
from app.modules.safety.reports import content, fingerprint

OPEN = ("pending", "reviewing")
DECISIONS = ("dismiss", "remove", "restrict", "remove-restrict")


async def redact(session: AsyncSession, trip: Trip, r: ContentReport) -> list[str]:
    """Remove only the reported material. Keep shared amounts and schedule slots."""
    target = r.target_id
    now = func.clock_timestamp()
    keys = []
    if r.kind == "journal":
        entry = await session.get(JournalEntry, target)
        if r.photo_index is None:
            keys = list(entry.photo_keys)
            await session.delete(entry)
        else:
            remaining = list(entry.photo_keys)
            keys.append(remaining.pop(r.photo_index))
            if not remaining and not entry.text:
                await session.delete(entry)
            else:
                entry.photo_keys = remaining
                entry.updated_at = now
        trip.journal_changed_at = now
    elif r.kind == "member":
        user = await session.get(User, target)
        if user.avatar_key:
            keys.append(user.avatar_key)
        user.display_name = "Thành viên"
        user.avatar_key = None
        await session.execute(
            update(Trip)
            .where(Trip.id.in_(select(TripMember.trip_id).where(TripMember.user_id == target)))
            .values(
                members_changed_at=now,
                journal_changed_at=now,
                expenses_changed_at=now,
                packing_changed_at=now,
            )
        )
        await session.execute(
            update(ItineraryItem).where(ItineraryItem.created_by == target).values(updated_at=now)
        )
    elif r.kind == "invite":
        invite = await session.get(TripInvite, target)
        invite.revoked_at = now
    elif r.kind == "trip":
        if trip.cover_key:
            keys.append(trip.cover_key)
        trip.cover_key = None
        trip.name = "Chuyến đi"
        trip.destination_place_id = None
        trip.version += 1
        trip.updated_at = now
    elif r.kind == "item":
        item = await session.get(ItineraryItem, target)
        await session.execute(
            update(JournalEntry)
            .where(
                JournalEntry.trip_id == trip.id,
                JournalEntry.item_id == target,
                JournalEntry.place_name == item.title,
            )
            .values(place_name=None, updated_at=now)
        )
        item.title = "Hoạt động"
        item.place_id = None
        item.note = None
        item.version += 1
        item.updated_at = now
        trip.journal_changed_at = now
    elif r.kind == "expense":
        expense = await session.get(Expense, target)
        expense.title = "Khoản chi"
        trip.expenses_changed_at = now
    elif r.kind == "packing":
        packing = await session.get(PackingItem, target)
        packing.title = "Đồ cần mang"
        trip.packing_changed_at = now
    else:
        raise ValueError("Unknown target")
    return keys


async def handle(
    session: AsyncSession, storage: ObjectStorage, report_id: uuid.UUID, action: str, note: str = ""
) -> dict:
    r = await session.get(ContentReport, report_id, with_for_update=True, populate_existing=True)
    if not r or r.status not in OPEN:
        raise ValueError("Report missing or already closed")
    if action not in ("review", *DECISIONS):
        raise ValueError("Unknown action")
    if action != "review" and (r.status != "reviewing" or not 1 <= len(note.strip()) <= 450):
        raise ValueError("Review first, then give a decision note of 1–450 characters")
    trip = await session.get(Trip, r.trip_id, with_for_update=True, populate_existing=True)
    data = None
    if trip and not trip.deleted_at:
        data = await content(session, trip, r.kind, r.target_id)
    if data and fingerprint(data, r.photo_index) != r.revision:
        data = None
    if action == "review":
        r.status = "reviewing"
        await session.commit()
        return dict(
            kind=r.kind,
            reason=r.reason,
            details=r.details,
            photo_index=r.photo_index,
            content=data or "removed or changed",
        )
    keys = []
    if action != "dismiss":
        if not data:
            raise ValueError("Content changed or gone. Verify separately or dismiss.")
        if action in ("restrict", "remove-restrict"):
            if r.kind not in ("member", "journal") or not r.subject_id:
                raise ValueError("Only verified members and journal authors can be restricted")
            subject = await session.get(User, r.subject_id, with_for_update=True)
            subject.posting_restricted = True
        if action in ("remove", "remove-restrict"):
            keys = await redact(session, trip, r)
    for key in keys:
        await session.execute(insert(PendingMediaDelete).values(key=key).on_conflict_do_nothing())
    r.status = "dismissed" if action == "dismiss" else "resolved"
    r.decision = f"{action}: {note.strip()}"
    await session.commit()
    for key in keys:
        await retry_delete(session, storage, key)
    return dict(status=r.status)


async def clean(session: AsyncSession, storage: ObjectStorage) -> None:
    await session.execute(
        delete(ContentReport).where(
            ContentReport.status.in_(("resolved", "dismissed")),
            ContentReport.updated_at < datetime.now(UTC) - timedelta(days=30),
        )
    )
    # Atomically hand expired uploads to the existing durable delete queue.
    due = (
        select(PendingMediaUpload.key)
        .where(PendingMediaUpload.check_after <= func.now())
        .with_for_update(skip_locked=True)
    )
    expired = (
        delete(PendingMediaUpload)
        .where(PendingMediaUpload.key.in_(due))
        .returning(PendingMediaUpload.key)
        .cte("expired")
    )
    await session.execute(
        insert(PendingMediaDelete)
        .from_select(["key"], select(expired.c.key))
        .on_conflict_do_nothing()
    )
    await session.commit()
    keys = list(await session.scalars(select(PendingMediaDelete.key)))
    failed = 0
    for key in keys:
        try:
            await retry_delete(session, storage, key)
        except Exception:
            await session.rollback()
            failed += 1
    if failed:
        raise RuntimeError(f"{failed} media deletions remain. Retry cleanup.")


async def run(args: argparse.Namespace) -> None:
    settings = load_settings()
    engine = create_engine(settings)
    try:
        async with create_sessionmaker(engine)() as session:
            storage = build_storage(settings)
            if args.action == "list":
                rows = await session.execute(
                    select(
                        ContentReport.id,
                        ContentReport.status,
                        ContentReport.kind,
                        ContentReport.reason,
                        ContentReport.created_at,
                    )
                    .where(ContentReport.status.in_(OPEN))
                    .order_by(ContentReport.created_at)
                )
                for row in rows:
                    print(*row)
            elif args.action == "cleanup":
                await clean(session, storage)
            elif args.action == "restore":
                user = await session.get(User, args.id, with_for_update=True)
                if not user or not user.posting_restricted:
                    raise ValueError("No restricted account with this ID")
                user.posting_restricted = False
                await session.commit()
            else:
                print(await handle(session, storage, args.id, args.action, args.note))
    finally:
        await engine.dispose()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["list", "review", *DECISIONS, "restore", "cleanup"])
    parser.add_argument("id", nargs="?", type=uuid.UUID, help="Report ID, or user ID for restore")
    parser.add_argument("--note", default="")
    args = parser.parse_args()
    if (args.action in ("list", "cleanup")) != (args.id is None):
        parser.error("Only list and cleanup run without an ID")
    try:
        asyncio.run(run(args))
    except ValueError as e:
        parser.error(str(e))
