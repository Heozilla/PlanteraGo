import asyncio
import uuid
from datetime import UTC, datetime, timedelta

import pytest
from sqlalchemy import select

from app.models import ContentReport, PendingMediaDelete, User
from app.modules.media.storage import FakeStorage
from app.modules.safety.moderate import clean, handle
from app.modules.users.service import delete_account
from tests.factories import add_member, make_user
from tests.integration.test_expenses import add_expense
from tests.integration.test_invites import JOIN, PREVIEW, create_invite, token_of
from tests.integration.test_journal import add_entry, add_item, photo
from tests.integration.trip_helpers import TRIPS, auth_for, create_trip


@pytest.fixture
async def group(client, session):
    owner = await make_user(session, display_name="Chủ")
    viewer = await make_user(session)
    trip = await create_trip(client, owner)
    await add_member(session, uuid.UUID(trip["id"]), viewer)
    return owner, viewer, trip, f"{TRIPS}/{trip['id']}"


async def report(client, path, user, kind, target, **extra):
    return await client.post(
        path + "/reports",
        headers=auth_for(user),
        json=dict(kind=kind, target_id=str(target), reason="privacy", **extra),
    )


async def test_private_report_and_validation(client, session, group):
    owner, viewer, trip, path = group
    outsider = await make_user(session)
    viewer.accepted_terms_version = None
    await session.commit()
    for _ in range(2):
        response = await report(client, path, viewer, "member", owner.id, details="  tên  ")
        assert response.status_code == 204 and not response.content
    r = (await session.scalars(select(ContentReport))).one()
    assert r.reporter_id == viewer.id and r.subject_id == owner.id and r.details == "tên"
    assert (await client.get(path + "/reports", headers=auth_for(owner))).status_code in (404, 405)
    assert (await report(client, path, outsider, "trip", trip["id"])).status_code == 404
    assert (await report(client, path, viewer, "member", outsider.id)).status_code == 404
    assert (await report(client, path, viewer, "member", viewer.id)).status_code == 422
    assert (
        await report(client, path, viewer, "member", owner.id, reporter_id=str(owner.id))
    ).status_code == 422
    assert (
        await report(client, path, viewer, "member", owner.id, details="a" * 501)
    ).status_code == 422
    other = await create_trip(client, owner)
    entry = await add_entry(client, other, owner)
    assert (await report(client, path, viewer, "journal", entry["id"])).status_code == 404
    for _ in range(21):
        response = await report(client, path, viewer, "trip", trip["id"])
    assert response.status_code == 429


async def test_moderate_photo_after_reporter_left(client, session, group):
    owner, viewer, trip, path = group
    storage = FakeStorage("https://test.invalid")
    keys = [photo(owner, "first"), photo(owner, "second")]
    post = await add_entry(client, trip, owner, photo_keys=keys)
    assert (
        await report(client, path, viewer, "journal", post["id"], photo_key="bad")
    ).status_code == 404
    assert (
        await report(client, path, viewer, "journal", post["id"], photo_key=keys[1])
    ).status_code == 204
    r = (await session.scalars(select(ContentReport))).one()
    assert r.photo_index == 1 and r.subject_id == owner.id
    assert (await client.post(path + "/leave", headers=auth_for(viewer))).status_code == 204
    result = await handle(session, storage, r.id, "review")
    assert result["content"]["photos"] == keys
    await handle(session, storage, r.id, "remove-restrict", "verified")
    assert storage.deleted == [keys[1]]
    visible = (await client.get(path + "/journal", headers=auth_for(owner))).json()
    assert visible[0]["photo_keys"] == keys[:1]
    res = await client.post(
        path + "/journal", headers=auth_for(owner), json={"day": "2027-01-02", "text": "hi"}
    )
    assert res.status_code == 403 and res.json()["error"]["code"] == "posting_restricted"
    assert (await report(client, path, owner, "trip", trip["id"])).status_code == 204
    assert (await client.get("/api/v1/me", headers=auth_for(owner))).status_code == 200


async def test_changed_post_not_removed_and_closed_reports_expire(client, session, group):
    owner, viewer, trip, path = group
    post = await add_entry(client, trip, owner)
    storage = FakeStorage("https://test.invalid")
    await report(client, path, viewer, "journal", post["id"])
    r = (await session.scalars(select(ContentReport))).one()
    await handle(session, storage, r.id, "review")
    response = await client.patch(
        path + "/journal/" + post["id"], headers=auth_for(owner), json={"text": "edited"}
    )
    assert response.status_code == 200
    with pytest.raises(ValueError, match="changed"):
        await handle(session, storage, r.id, "remove", "test")
    await handle(session, storage, r.id, "dismiss", "changed")
    r.updated_at = datetime.now(UTC) - timedelta(days=31)
    await session.commit()
    await clean(session, storage)
    assert await session.scalar(select(ContentReport)) is None


async def test_invite_report_without_join_and_revoke(client, session, group):
    owner, _, trip, path = group
    outsider = await make_user(session)
    invite = (await create_invite(client, trip, owner)).json()
    body = dict(token=token_of(invite), trip_id=trip["id"], reason="spam")

    async def send():
        return await client.post("/api/v1/invites/report", headers=auth_for(outsider), json=body)

    assert (await send()).status_code == 204
    r = (await session.scalars(select(ContentReport))).one()
    assert r.kind == "invite" and r.target_id == uuid.UUID(invite["id"])
    storage = FakeStorage("https://test.invalid")
    await handle(session, storage, r.id, "review")
    await handle(session, storage, r.id, "remove", "spam")
    assert (await send()).status_code == 404


async def test_personal_block_and_ban_are_independent(client, session, group):
    owner, viewer, trip, path = group
    post = await add_entry(client, trip, owner)
    invite = (await create_invite(client, trip, owner)).json()
    code = {"code": invite["room_code"]}
    v = auth_for(viewer)
    o = auth_for(owner)
    assert (await client.put(f"{path}/blocks/{owner.id}", headers=v)).status_code == 204
    assert (await client.get(path + "/journal", headers=v)).json() == []
    assert (await client.get(path + "/journal", headers=o)).json()[0]["id"] == post["id"]
    members = (await client.get(path + "/members", headers=v)).json()
    assert members[0]["blocked"] and members[0]["display_name"] != "Chủ"
    assert (await client.get("/api/v1/me/blocks", headers=v)).json()[0]["user_id"] == str(owner.id)
    assert (await client.get(PREVIEW, headers=v, params=code)).status_code == 404
    assert (await client.delete(f"/api/v1/me/blocks/{owner.id}", headers=v)).status_code == 204
    assert len((await client.get(path + "/journal", headers=v)).json()) == 1
    ban = f"{path}/bans/{viewer.id}"
    assert (await client.put(ban, headers=v)).status_code == 403
    assert (await client.put(ban, headers=o)).status_code == 204
    assert (await client.get(path, headers=v)).status_code == 404
    assert (await client.get(path + "/bans", headers=o)).json()[0]["user_id"] == str(viewer.id)
    for body in (code, {"token": token_of(invite)}):
        assert (await client.get(PREVIEW, headers=v, params=body)).status_code == 404
        assert (await client.post(JOIN, headers=v, json=body)).status_code == 404
    assert (await client.delete(ban, headers=o)).status_code == 204
    assert (await client.post(JOIN, headers=v, json=code)).status_code == 200


async def test_shared_targets_and_actor_roles(client, session, group):
    owner, viewer, trip, path = group
    editor = await make_user(session)
    await add_member(session, uuid.UUID(trip["id"]), editor, "editor")
    item = await add_item(client, trip, editor, "Đi dạo")
    expense = await add_expense(client, trip, editor)
    packing = (
        await client.post(path + "/packing", headers=auth_for(owner), json={"title": "Áo"})
    ).json()
    for user, kind, target in [
        (owner, "item", item["id"]),
        (editor, "trip", trip["id"]),
        (viewer, "expense", expense["id"]),
        (viewer, "packing", packing["id"]),
        (viewer, "member", editor.id),
    ]:
        assert (await report(client, path, user, kind, target)).status_code == 204
    storage = FakeStorage("https://test.invalid")
    rows = list(await session.scalars(select(ContentReport)))
    assert len(rows) == 5
    for r in rows:
        await handle(session, storage, r.id, "review")
        await handle(session, storage, r.id, "remove", "verified")
    assert (await client.get(path + "/expenses", headers=auth_for(viewer))).json()[
        "total_spent_vnd"
    ] == 50000
    assert (await client.get(path + "/packing", headers=auth_for(viewer))).json()[0][
        "title"
    ] != "Áo"


async def test_failed_account_media_cleanup_retries(session):
    class Broken(FakeStorage):
        async def delete(self, key):
            raise OSError

    user = await make_user(session)
    key = f"avatars/{user.id}/a.jpg"
    user.avatar_key = key
    await session.commit()
    await delete_account(session, user, Broken("https://test.invalid"))
    assert await session.get(PendingMediaDelete, key)
    storage = FakeStorage("https://test.invalid")
    await clean(session, storage)
    assert storage.deleted == [key] and not await session.get(PendingMediaDelete, key)


async def test_interrupted_account_deletion_preserves_entire_media_batch(client, session):
    class Interrupted(FakeStorage):
        async def delete(self, key):
            raise asyncio.CancelledError

    owner = await make_user(session)
    trip = await create_trip(client, owner)
    photos = [photo(owner, "one"), photo(owner, "two")]
    await add_entry(client, trip, owner, photo_keys=photos)
    uid = owner.id
    avatar = f"avatars/{uid}/profile.jpg"
    owner.avatar_key = avatar
    await session.commit()
    with pytest.raises(asyncio.CancelledError):
        await delete_account(session, owner, Interrupted("https://test.invalid"))

    # Simulate closing a cancelled request. Only committed work can be recovered.
    await session.rollback()
    assert await session.get(User, uid) is None
    expected = {avatar, *photos}
    assert set(await session.scalars(select(PendingMediaDelete.key))) == expected
    storage = FakeStorage("https://test.invalid")
    await clean(session, storage)
    await clean(session, storage)
    assert sorted(storage.deleted) == sorted(expected)
    assert await session.scalar(select(PendingMediaDelete.key)) is None


async def test_cleanup_preserves_still_referenced_media(session):
    user = await make_user(session)
    key = f"avatars/{user.id}/current.jpg"
    user.avatar_key = key
    session.add(PendingMediaDelete(key=key))
    await session.commit()
    storage = FakeStorage("https://test.invalid")
    await clean(session, storage)
    assert not storage.deleted
    assert await session.get(PendingMediaDelete, key) is None
