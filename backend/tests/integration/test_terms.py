from datetime import datetime

import httpx
from sqlalchemy.ext.asyncio import AsyncSession

from tests.factories import make_user
from tests.integration.test_auth_email import ME, REFRESH, bearer, register
from tests.integration.trip_helpers import TRIPS, auth_for, create_trip, trip_body

ACCEPT = f"{ME}/terms/accept"
UPLOAD = "/api/v1/media/upload-url"


async def test_accept_current_terms_once_and_keep_on_refresh(client: httpx.AsyncClient) -> None:
    pair = await register(client)
    headers = bearer(pair["access_token"])
    user = pair["user"]
    version = user["terms_version"]
    assert user["accepted_terms_version"] is user["terms_accepted_at"] is None
    denied = await client.post(TRIPS, json=trip_body(), headers=headers)
    assert denied.status_code == 403
    assert denied.json()["error"]["code"] == "terms_required"
    assert denied.json()["error"]["terms_version"] == version
    assert (await client.get(TRIPS, headers=headers)).status_code == 200

    assert (await client.post(ACCEPT, json={"version": version})).status_code == 401
    for body in [{}, {"version": True}, {"version": version, "accepted_at": "yesterday"}]:
        assert (await client.post(ACCEPT, json=body, headers=headers)).status_code == 422
    wrong = await client.post(ACCEPT, json={"version": version + 1}, headers=headers)
    assert wrong.status_code == 409
    assert (await client.get(ME, headers=headers)).json()["terms_accepted_at"] is None

    accepted = await client.post(ACCEPT, json={"version": version}, headers=headers)
    assert accepted.status_code == 200
    assert accepted.json()["accepted_terms_version"] == version
    timestamp = accepted.json()["terms_accepted_at"]
    assert datetime.fromisoformat(timestamp).tzinfo is not None
    retry = await client.post(ACCEPT, json={"version": version}, headers=headers)
    assert retry.json()["terms_accepted_at"] == timestamp
    refreshed = await client.post(REFRESH, json={"refresh_token": pair["refresh_token"]})
    assert refreshed.json()["user"] == accepted.json()
    assert (await client.post(TRIPS, json=trip_body(), headers=headers)).status_code == 201


async def test_no_consent_blocks_sharing_but_allows_account_deletion(
    client: httpx.AsyncClient,
) -> None:
    headers = bearer((await register(client))["access_token"])
    for purpose in ("avatar", "trip_cover", "journal"):
        upload = {"purpose": purpose, "content_type": "image/jpeg", "size": 123}
        response = await client.post(UPLOAD, json=upload, headers=headers)
        assert response.status_code == 403
        assert response.json()["error"]["code"] == "terms_required"
    edit = await client.patch(ME, json={"display_name": "Mai"}, headers=headers)
    assert edit.status_code == 403
    join = await client.post("/api/v1/invites/join", json={"code": "ABC234"}, headers=headers)
    assert join.status_code == 403
    delete = await client.request("DELETE", ME, json={"password": "matkhau123"}, headers=headers)
    assert delete.status_code == 204


async def test_existing_member_must_accept_new_terms_before_writing(
    client: httpx.AsyncClient, session: AsyncSession
) -> None:
    owner = await make_user(session)
    headers = auth_for(owner)
    trip = await create_trip(client, owner)
    path = f"{TRIPS}/{trip['id']}"
    owner.accepted_terms_version = 0
    await session.commit()
    assert (await client.get(path, headers=headers)).status_code == 200
    for method, suffix in [
        ("PATCH", ""),
        ("POST", "/invites"),
        ("POST", "/items"),
        ("PATCH", "/items/id"),
        ("POST", "/journal"),
        ("PATCH", "/journal/id"),
        ("POST", "/packing"),
        ("PATCH", "/packing/id"),
        ("POST", "/expenses"),
        ("PATCH", "/expenses/id"),
        ("PUT", "/expenses/budget"),
    ]:
        response = await client.request(method, path + suffix, json={}, headers=headers)
        assert response.status_code == 403, (suffix, response.text)
        assert response.json()["error"]["code"] == "terms_required"
    version = (await client.get(ME, headers=headers)).json()["terms_version"]
    accepted = await client.post(ACCEPT, json={"version": version}, headers=headers)
    assert accepted.json()["accepted_terms_version"] == version
    assert (await client.post(TRIPS, json=trip_body(), headers=headers)).status_code == 201
