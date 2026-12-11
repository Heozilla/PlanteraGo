"""Every trip endpoint enforces membership and role on the server, not only in the app."""

import httpx
import pytest
from sqlalchemy.ext.asyncio import AsyncSession

from tests.factories import add_member, make_user
from tests.integration.trip_helpers import TRIPS, auth_for, create_trip

ROLES = ["owner", "editor", "viewer", "stranger"]

# (method, path suffix, body, expected status per role)
CASES = [
    ("GET", "", None, {"owner": 200, "editor": 200, "viewer": 200, "stranger": 404}),
    (
        "PATCH",
        "",
        {"version": 1, "name": "Đổi tên"},
        {"owner": 200, "editor": 200, "viewer": 403, "stranger": 404},
    ),
    ("DELETE", "", None, {"owner": 204, "editor": 403, "viewer": 403, "stranger": 404}),
    ("GET", "/members", None, {"owner": 200, "editor": 200, "viewer": 200, "stranger": 404}),
]


@pytest.mark.parametrize("role", ROLES)
@pytest.mark.parametrize(("method", "suffix", "body", "expected"), CASES)
async def test_trip_permissions(
    client: httpx.AsyncClient,
    session: AsyncSession,
    role: str,
    method: str,
    suffix: str,
    body: dict | None,
    expected: dict[str, int],
) -> None:
    owner = await make_user(session)
    trip = await create_trip(client, owner)
    caller = owner
    if role != "owner":
        caller = await make_user(session)
        if role != "stranger":
            await add_member(session, trip["id"], caller, role)

    response = await client.request(
        method, f"{TRIPS}/{trip['id']}{suffix}", json=body, headers=auth_for(caller)
    )

    assert response.status_code == expected[role], response.text
    if response.status_code == 403:
        assert response.json()["error"]["code"] == "forbidden"
    if response.status_code == 404:
        assert response.json()["error"]["code"] == "trip_not_found"


async def test_deleted_trip_is_gone_for_everyone(
    client: httpx.AsyncClient, session: AsyncSession
) -> None:
    owner = await make_user(session)
    viewer = await make_user(session)
    trip = await create_trip(client, owner)
    await add_member(session, trip["id"], viewer, "viewer")

    deleted = await client.delete(f"{TRIPS}/{trip['id']}", headers=auth_for(owner))
    assert deleted.status_code == 204

    for user in (owner, viewer):
        response = await client.get(f"{TRIPS}/{trip['id']}", headers=auth_for(user))
        assert response.status_code == 404
        assert (await client.get(TRIPS, headers=auth_for(user))).json() == []


async def test_trip_endpoints_require_login(client: httpx.AsyncClient) -> None:
    assert (await client.get(TRIPS)).status_code == 401
    assert (await client.post(TRIPS, json={})).status_code == 401
