import re
from datetime import UTC, datetime, timedelta

import httpx
import pytest
from sqlalchemy import update
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import TripInvite, User
from tests.factories import add_member, make_user
from tests.integration.trip_helpers import TRIPS, auth_for, create_trip

PREVIEW = "/api/v1/invites/preview"
JOIN = "/api/v1/invites/join"
ROOM_CODE = re.compile(r"^[A-HJ-NP-Z2-9]{6}$")


@pytest.fixture
async def owner(session: AsyncSession) -> User:
    return await make_user(session, display_name="Chủ chuyến")


@pytest.fixture
async def trip(client: httpx.AsyncClient, owner: User) -> dict:
    return await create_trip(client, owner, name="Phú Quốc")


async def create_invite(
    client: httpx.AsyncClient, trip: dict, user: User, role: str = "viewer", **extra: object
) -> httpx.Response:
    return await client.post(
        f"{TRIPS}/{trip['id']}/invites", json={"role": role, **extra}, headers=auth_for(user)
    )


def token_of(invite: dict) -> str:
    return invite["link_url"].rsplit("/", 1)[1]


async def test_owner_creates_editor_invite(
    client: httpx.AsyncClient, owner: User, trip: dict
) -> None:
    response = await create_invite(client, trip, owner, "editor")

    assert response.status_code == 201, response.text
    invite = response.json()
    assert invite["role"] == "editor"
    assert ROOM_CODE.match(invite["room_code"])
    assert invite["link_url"].startswith("https://planterago.test/j/")
    assert len(token_of(invite)) >= 40
    expires = datetime.fromisoformat(invite["expires_at"])
    assert abs(expires - (datetime.now(UTC) + timedelta(days=7))) < timedelta(minutes=1)
    assert invite["use_count"] == 0
    assert invite["created_by"] == str(owner.id)


async def test_invite_custom_expiry_and_limits(
    client: httpx.AsyncClient, owner: User, trip: dict
) -> None:
    ok = await create_invite(client, trip, owner, expires_in_days=1)
    assert ok.status_code == 201
    expires = datetime.fromisoformat(ok.json()["expires_at"])
    assert abs(expires - (datetime.now(UTC) + timedelta(days=1))) < timedelta(minutes=1)

    for days in (0, 31):
        bad = await create_invite(client, trip, owner, expires_in_days=days)
        assert bad.status_code == 422
    owner_role = await create_invite(client, trip, owner, "owner")
    assert owner_role.status_code == 422


async def test_editor_can_only_invite_viewer(
    client: httpx.AsyncClient, session: AsyncSession, trip: dict
) -> None:
    editor = await make_user(session)
    viewer = await make_user(session)
    await add_member(session, trip["id"], editor, "editor")
    await add_member(session, trip["id"], viewer, "viewer")

    as_editor = await create_invite(client, trip, editor, "editor")
    assert as_editor.status_code == 403
    assert as_editor.json()["error"]["code"] == "forbidden"
    assert (await create_invite(client, trip, editor, "viewer")).status_code == 201
    assert (await create_invite(client, trip, viewer, "viewer")).status_code == 403


async def test_list_invites_shows_active_only(
    client: httpx.AsyncClient, owner: User, trip: dict, session: AsyncSession
) -> None:
    active = (await create_invite(client, trip, owner)).json()
    revoked = (await create_invite(client, trip, owner)).json()
    expired = (await create_invite(client, trip, owner)).json()
    await client.delete(f"{TRIPS}/{trip['id']}/invites/{revoked['id']}", headers=auth_for(owner))
    await session.execute(
        update(TripInvite)
        .where(TripInvite.id == expired["id"])
        .values(expires_at=datetime.now(UTC) - timedelta(seconds=1))
    )
    await session.commit()

    response = await client.get(f"{TRIPS}/{trip['id']}/invites", headers=auth_for(owner))

    assert response.status_code == 200
    invites = response.json()
    assert [i["id"] for i in invites] == [active["id"]]
    assert invites[0]["room_code"] == active["room_code"]
    assert invites[0]["link_url"] is None  # the token is only shown once, on creation


async def test_preview_by_code_and_token(
    client: httpx.AsyncClient, owner: User, trip: dict, session: AsyncSession
) -> None:
    invite = (await create_invite(client, trip, owner, "editor")).json()
    guest = await make_user(session)

    for params in ({"code": invite["room_code"]}, {"token": token_of(invite)}):
        response = await client.get(PREVIEW, params=params, headers=auth_for(guest))
        assert response.status_code == 200, response.text
        assert response.json() == {
            "trip_id": trip["id"],
            "trip_name": "Phú Quốc",
            "owner_name": "Chủ chuyến",
            "start_date": trip["start_date"],
            "end_date": trip["end_date"],
            "member_count": 1,
            "role": "editor",
            "already_member": False,
        }

    mine = await client.get(PREVIEW, params={"code": invite["room_code"]}, headers=auth_for(owner))
    assert mine.json()["already_member"] is True


async def test_preview_invalid_invites(
    client: httpx.AsyncClient, owner: User, trip: dict, session: AsyncSession
) -> None:
    guest = await make_user(session)
    expired = (await create_invite(client, trip, owner)).json()
    revoked = (await create_invite(client, trip, owner)).json()
    await session.execute(
        update(TripInvite)
        .where(TripInvite.id == expired["id"])
        .values(expires_at=datetime.now(UTC) - timedelta(seconds=1))
    )
    await session.commit()
    await client.delete(f"{TRIPS}/{trip['id']}/invites/{revoked['id']}", headers=auth_for(owner))

    for params in (
        {"code": expired["room_code"]},
        {"token": token_of(revoked)},
        {"code": "ZZZZZZ"},
        {"token": "nope"},
    ):
        response = await client.get(PREVIEW, params=params, headers=auth_for(guest))
        assert response.status_code == 404, params
        assert response.json()["error"]["code"] == "invite_invalid"

    both = await client.get(
        PREVIEW, params={"code": "ABCDEF", "token": "x"}, headers=auth_for(guest)
    )
    neither = await client.get(PREVIEW, headers=auth_for(guest))
    assert both.status_code == neither.status_code == 422


async def test_preview_of_deleted_trip_is_invalid(
    client: httpx.AsyncClient, owner: User, trip: dict, session: AsyncSession
) -> None:
    invite = (await create_invite(client, trip, owner)).json()
    await client.delete(f"{TRIPS}/{trip['id']}", headers=auth_for(owner))
    guest = await make_user(session)

    response = await client.get(
        PREVIEW, params={"code": invite["room_code"]}, headers=auth_for(guest)
    )

    assert response.status_code == 404
    assert response.json()["error"]["code"] == "invite_invalid"


async def test_join_adds_member(
    client: httpx.AsyncClient, owner: User, trip: dict, session: AsyncSession
) -> None:
    invite = (await create_invite(client, trip, owner, "editor")).json()
    guest = await make_user(session, display_name="Khách")

    response = await client.post(JOIN, json={"token": token_of(invite)}, headers=auth_for(guest))

    assert response.status_code == 200, response.text
    assert response.json() == {"trip_id": trip["id"], "role": "editor"}
    fetched = await client.get(f"{TRIPS}/{trip['id']}", headers=auth_for(guest))
    assert fetched.status_code == 200
    assert fetched.json()["my_role"] == "editor"
    assert fetched.json()["member_count"] == 2
    invites = (await client.get(f"{TRIPS}/{trip['id']}/invites", headers=auth_for(owner))).json()
    assert invites[0]["use_count"] == 1


async def test_join_existing_member_upgrade_only(
    client: httpx.AsyncClient, owner: User, trip: dict, session: AsyncSession
) -> None:
    viewer = await make_user(session)
    editor = await make_user(session)
    await add_member(session, trip["id"], viewer, "viewer")
    await add_member(session, trip["id"], editor, "editor")
    editor_invite = (await create_invite(client, trip, owner, "editor")).json()
    viewer_invite = (await create_invite(client, trip, owner, "viewer")).json()

    up = await client.post(
        JOIN, json={"code": editor_invite["room_code"]}, headers=auth_for(viewer)
    )
    same = await client.post(
        JOIN, json={"code": viewer_invite["room_code"]}, headers=auth_for(editor)
    )
    mine = await client.post(
        JOIN, json={"code": viewer_invite["room_code"]}, headers=auth_for(owner)
    )

    assert up.json() == {"trip_id": trip["id"], "role": "editor"}
    assert same.json() == {"trip_id": trip["id"], "role": "editor"}
    assert mine.json() == {"trip_id": trip["id"], "role": "owner"}
    members = (await client.get(f"{TRIPS}/{trip['id']}/members", headers=auth_for(owner))).json()
    assert sorted(m["role"] for m in members) == ["editor", "editor", "owner"]


async def test_join_full_trip_409(
    client: httpx.AsyncClient, owner: User, trip: dict, session: AsyncSession
) -> None:
    for _ in range(49):
        await add_member(session, trip["id"], await make_user(session, password=None))
    invite = (await create_invite(client, trip, owner)).json()
    guest = await make_user(session)

    response = await client.post(JOIN, json={"code": invite["room_code"]}, headers=auth_for(guest))

    assert response.status_code == 409
    assert response.json()["error"]["code"] == "trip_full"


async def test_owner_revokes_invite(
    client: httpx.AsyncClient, owner: User, trip: dict, session: AsyncSession
) -> None:
    invite = (await create_invite(client, trip, owner)).json()
    editor = await make_user(session)
    await add_member(session, trip["id"], editor, "editor")
    url = f"{TRIPS}/{trip['id']}/invites/{invite['id']}"

    assert (await client.delete(url, headers=auth_for(editor))).status_code == 403
    assert (await client.delete(url, headers=auth_for(owner))).status_code == 204

    guest = await make_user(session)
    join = await client.post(JOIN, json={"code": invite["room_code"]}, headers=auth_for(guest))
    assert join.status_code == 404
    assert join.json()["error"]["code"] == "invite_invalid"

    unknown = await client.delete(
        f"{TRIPS}/{trip['id']}/invites/00000000-0000-4000-8000-000000000000",
        headers=auth_for(owner),
    )
    assert unknown.status_code == 404
    assert unknown.json()["error"]["code"] == "invite_not_found"


async def test_room_code_lookup_case_insensitive_and_trimmed(
    client: httpx.AsyncClient, owner: User, trip: dict, session: AsyncSession
) -> None:
    invite = (await create_invite(client, trip, owner)).json()
    guest = await make_user(session)
    messy = f"  {invite['room_code'].lower()} "

    preview = await client.get(PREVIEW, params={"code": messy}, headers=auth_for(guest))
    join = await client.post(JOIN, json={"code": messy}, headers=auth_for(guest))

    assert preview.status_code == 200
    assert join.status_code == 200


async def test_invite_endpoints_require_login(client: httpx.AsyncClient) -> None:
    assert (await client.get(PREVIEW, params={"code": "ABCDEF"})).status_code == 401
    assert (await client.post(JOIN, json={"code": "ABCDEF"})).status_code == 401
