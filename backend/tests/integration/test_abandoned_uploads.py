"""Exercise direct uploads independently of the client's best-effort discard call."""

import asyncio
from datetime import timedelta

import pytest
from fastapi import Request, Response
from sqlalchemy import func, select, update

from app.models import PendingMediaDelete, PendingMediaUpload
from app.modules.media.storage import FakeStorage, claim_upload, get_storage
from app.modules.safety.moderate import clean
from tests.conftest import client_for
from tests.factories import add_member, make_user
from tests.integration.trip_helpers import auth_for, create_trip


class PhotoStore(FakeStorage):
    def __init__(self):
        super().__init__("http://test/photos")
        self.files = set()
        self.offline = False

    async def delete(self, key):
        if self.offline:
            raise OSError("storage offline")
        self.files.discard(key)
        await super().delete(key)


@pytest.fixture
def storage(app):
    store = PhotoStore()
    app.dependency_overrides[get_storage] = lambda: store

    @app.put("/photos/{key:path}")
    async def put(key: str):
        store.files.add(key)

    @app.get("/photos/{key:path}")
    async def get(key: str):
        return Response(status_code=200 if key in store.files else 404)

    return store


async def upload(client, headers, purpose):
    response = await client.post(
        "/api/v1/media/upload-url",
        headers=headers,
        json={"purpose": purpose, "content_type": "image/jpeg", "size": 4},
    )
    assert response.status_code == 200
    data = response.json()
    assert (await client.put(data["upload_url"], content=b"jpeg")).is_success
    assert (await client.get(data["public_url"])).status_code == 200
    return data["key"], data["public_url"]


@pytest.mark.parametrize("purpose", ["avatar", "trip_cover", "journal"])
async def test_abandoned_upload_outlives_account_then_expires(app, storage, session, purpose):
    @app.middleware("http")
    async def fail_cover(request: Request, call_next):
        if request.method == "PATCH" and "/trips/" in request.url.path:
            return Response(status_code=503)
        return await call_next(request)

    owner = await make_user(session)
    headers = auth_for(owner)
    async with client_for(app) as client:
        if purpose == "trip_cover":
            trip = await create_trip(client, owner)
        key, url = await upload(client, headers, purpose)
        if purpose == "avatar":
            res = await client.patch(
                "/api/v1/me", headers=headers, json={"avatar_key": key, "display_name": " "}
            )
            assert res.status_code == 422
        elif purpose == "trip_cover":
            res = await client.patch(
                f"/api/v1/trips/{trip['id']}",
                headers=headers,
                json={"cover_key": key, "version": trip["version"]},
            )
            assert res.status_code == 503
        # Journal: the process died after PUT, before saving or calling /media/discard.
        res = await client.request(
            "DELETE", "/api/v1/me", headers=headers, json={"password": "matkhau123"}
        )
        assert res.status_code == 204
        await clean(session, storage)
        assert (await client.get(url)).status_code == 200
        await expire_uploads(session)
        await clean(session, storage)
        await clean(session, storage)
        assert (await client.get(url)).status_code == 404
        assert storage.deleted == [key]


async def expire_uploads(session):
    await session.execute(update(PendingMediaUpload).values(check_after=func.now()))
    await session.commit()


async def test_saved_uploads_survive_cleanup_and_failed_save_can_retry(client, storage, session):
    owner = await make_user(session)
    headers = auth_for(owner)
    trip = await create_trip(client, owner)
    avatar, avatar_url = await upload(client, headers, "avatar")
    cover, cover_url = await upload(client, headers, "trip_cover")
    photo, photo_url = await upload(client, headers, "journal")
    await clean(session, storage)
    assert not storage.deleted

    res = await client.patch("/api/v1/me", headers=headers, json={"avatar_key": avatar})
    assert res.status_code == 200
    path = f"/api/v1/trips/{trip['id']}"
    for version, status in [(99, 409), (trip["version"], 200)]:
        res = await client.patch(
            path, headers=headers, json={"cover_key": cover, "version": version}
        )
        assert res.status_code == status
    await create_trip(client, owner, cover_key=cover)

    # The journal validates its linked item after claiming the upload. A failed
    # transaction must leave that upload available for the next save.
    post = {"day": "2027-01-02", "photo_keys": [photo]}
    res = await client.post(
        path + "/journal", headers=headers, json={**post, "item_id": trip["id"]}
    )
    assert res.status_code == 422
    assert await session.scalar(select(PendingMediaUpload.key)) == photo
    res = await client.post(path + "/journal", headers=headers, json=post)
    assert res.status_code == 201
    assert await session.scalar(select(PendingMediaUpload.key)) is None

    await expire_uploads(session)
    await clean(session, storage)
    for url in [avatar_url, cover_url, photo_url]:
        assert (await client.get(url)).status_code == 200
    assert not storage.deleted


async def test_expired_upload_retries_after_storage_outage(client, storage, session):
    headers = auth_for(await make_user(session))
    key, url = await upload(client, headers, "avatar")
    await expire_uploads(session)
    storage.offline = True
    with pytest.raises(RuntimeError, match="1 media deletions remain"):
        await clean(session, storage)
    assert await session.get(PendingMediaDelete, key)
    assert (await client.get(url)).status_code == 200
    # A delayed save must not recreate a reference once cleanup has won the race.
    res = await client.patch("/api/v1/me", headers=headers, json={"avatar_key": key})
    assert res.status_code == 400
    storage.offline = False
    await clean(session, storage)
    assert (await client.get(url)).status_code == 404
    assert await session.get(PendingMediaDelete, key) is None


async def test_cleanup_skips_in_flight_save(app, client, storage, session):
    user = await make_user(session)
    key, url = await upload(client, auth_for(user), "avatar")
    await expire_uploads(session)
    await claim_upload(session, key, "avatar", user.id)
    user.avatar_key = key
    async with app.state.sessionmaker() as worker:
        async with asyncio.timeout(5):
            await clean(worker, storage)
    await session.commit()
    await clean(session, storage)
    assert (await client.get(url)).status_code == 200
    assert not storage.deleted


async def test_unused_url_and_discarded_journal_do_not_leave_work(client, storage, session):
    headers = auth_for(await make_user(session))
    key, url = await upload(client, headers, "journal")
    res = await client.post("/api/v1/media/discard", headers=headers, json={"keys": [key]})
    assert res.status_code == 204
    assert (await client.get(url)).status_code == 404
    assert await session.get(PendingMediaUpload, key) is None

    # The signed PUT was never sent. R2 deletion of a missing key is idempotent.
    res = await client.post(
        "/api/v1/media/upload-url",
        headers=headers,
        json={"purpose": "avatar", "content_type": "image/jpeg", "size": 4},
    )
    unused = res.json()["key"]
    delay = await session.scalar(select(PendingMediaUpload.check_after - func.clock_timestamp()))
    assert timedelta(hours=23) < delay <= timedelta(hours=24)
    await expire_uploads(session)
    await clean(session, storage)
    await clean(session, storage)
    assert storage.deleted == [key, unused]
    assert await session.scalar(select(PendingMediaUpload.key)) is None


async def test_transferred_cover_survives_even_if_queued_for_cleanup(client, storage, session):
    owner = await make_user(session)
    heir = await make_user(session)
    headers = auth_for(owner)
    key, url = await upload(client, headers, "trip_cover")
    await create_trip(client, owner, cover_key=key)
    shared = await create_trip(client, owner, cover_key=key)
    await add_member(session, shared["id"], heir)
    res = await client.request(
        "DELETE", "/api/v1/me", headers=headers, json={"password": "matkhau123"}
    )
    assert res.status_code == 204
    # Simulate stale work after the original owner's solo trip was deleted.
    session.add(PendingMediaDelete(key=key))
    await session.commit()
    await clean(session, storage)
    assert not storage.deleted
    assert (await client.get(url)).status_code == 200
    res = await client.patch(
        f"/api/v1/trips/{shared['id']}",
        headers=auth_for(heir),
        json={"cover_key": None, "version": shared["version"]},
    )
    assert res.status_code == 200
    assert (await client.get(url)).status_code == 404
