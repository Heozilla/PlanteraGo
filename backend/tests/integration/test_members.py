import uuid

import httpx
import pytest
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.deps import TripAccess
from app.core.errors import AppError
from app.models import Trip, TripMember, User
from app.modules.media.storage import FakeStorage
from app.modules.trips.schemas import MemberRoleIn
from app.modules.trips.service import change_role
from tests.factories import add_member, make_user
from tests.integration.trip_helpers import TRIPS, auth_for, create_trip


@pytest.fixture
async def owner(session: AsyncSession) -> User:
    return await make_user(session)


@pytest.fixture
async def trip(client: httpx.AsyncClient, owner: User) -> dict:
    return await create_trip(client, owner)


def member_url(trip: dict, user: User) -> str:
    return f"{TRIPS}/{trip['id']}/members/{user.id}"


async def roles(client: httpx.AsyncClient, trip: dict, as_user: User) -> dict[str, str]:
    members = (await client.get(f"{TRIPS}/{trip['id']}/members", headers=auth_for(as_user))).json()
    return {m["user_id"]: m["role"] for m in members}


async def test_owner_changes_role_and_removes(
    client: httpx.AsyncClient, owner: User, trip: dict, session: AsyncSession
) -> None:
    member = await make_user(session)
    await add_member(session, trip["id"], member, "viewer")

    promoted = await client.patch(
        member_url(trip, member), json={"role": "editor"}, headers=auth_for(owner)
    )
    assert promoted.status_code == 200
    assert promoted.json()["role"] == "editor"
    assert promoted.json()["user_id"] == str(member.id)

    removed = await client.delete(member_url(trip, member), headers=auth_for(owner))
    assert removed.status_code == 204
    gone = await client.get(f"{TRIPS}/{trip['id']}", headers=auth_for(member))
    assert gone.status_code == 404


async def test_only_owner_manages_members(
    client: httpx.AsyncClient, owner: User, trip: dict, session: AsyncSession
) -> None:
    editor = await make_user(session)
    viewer = await make_user(session)
    await add_member(session, trip["id"], editor, "editor")
    await add_member(session, trip["id"], viewer, "viewer")

    patch = await client.patch(
        member_url(trip, viewer), json={"role": "editor"}, headers=auth_for(editor)
    )
    delete = await client.delete(member_url(trip, viewer), headers=auth_for(editor))

    assert patch.status_code == delete.status_code == 403


async def test_cannot_change_own_owner_role_or_remove_owner(
    client: httpx.AsyncClient, owner: User, trip: dict
) -> None:
    for response in (
        await client.patch(
            member_url(trip, owner), json={"role": "editor"}, headers=auth_for(owner)
        ),
        await client.delete(member_url(trip, owner), headers=auth_for(owner)),
    ):
        assert response.status_code == 400
        assert response.json()["error"]["code"] == "owner_immutable"


async def test_unknown_member_404(
    client: httpx.AsyncClient, owner: User, trip: dict, session: AsyncSession
) -> None:
    stranger = await make_user(session)

    response = await client.patch(
        member_url(trip, stranger), json={"role": "editor"}, headers=auth_for(owner)
    )

    assert response.status_code == 404
    assert response.json()["error"]["code"] == "member_not_found"


async def test_owner_transfer_via_role_patch(
    client: httpx.AsyncClient, owner: User, trip: dict, session: AsyncSession
) -> None:
    heir = await make_user(session)
    await add_member(session, trip["id"], heir, "viewer")

    response = await client.patch(
        member_url(trip, heir), json={"role": "owner"}, headers=auth_for(owner)
    )

    assert response.status_code == 200
    assert response.json()["role"] == "owner"
    assert await roles(client, trip, heir) == {str(heir.id): "owner", str(owner.id): "editor"}
    fetched = (await client.get(f"{TRIPS}/{trip['id']}", headers=auth_for(heir))).json()
    assert fetched["owner_id"] == str(heir.id)
    assert fetched["my_role"] == "owner"
    # The previous owner lost owner-only rights.
    assert (
        await client.delete(f"{TRIPS}/{trip['id']}", headers=auth_for(owner))
    ).status_code == 403


async def test_stale_owner_check_cannot_make_two_owners(
    client: httpx.AsyncClient, owner: User, trip: dict, session: AsyncSession
) -> None:
    """A double tap on "transfer ownership": the second request passed the owner check before
    the first one committed. It must be refused, not make a second owner."""
    a = await make_user(session)
    b = await make_user(session)
    await add_member(session, trip["id"], a, "editor")
    await add_member(session, trip["id"], b, "editor")
    tid = uuid.UUID(trip["id"])
    a_id, b_id, a_headers = str(a.id), str(b.id), auth_for(a)
    stale = TripAccess(
        trip=await session.get(Trip, tid),
        member=await session.get(TripMember, (tid, owner.id)),
    )

    first = await client.patch(member_url(trip, a), json={"role": "owner"}, headers=auth_for(owner))
    assert first.status_code == 200

    with pytest.raises(AppError) as refused:
        await change_role(
            session, FakeStorage("https://x"), stale, b_id, MemberRoleIn(role="owner")
        )
    assert refused.value.status == 403
    await session.rollback()

    members = await client.get(f"{TRIPS}/{trip['id']}/members", headers=a_headers)
    current = {m["user_id"]: m["role"] for m in members.json()}
    assert list(current.values()).count("owner") == 1
    assert current[a_id] == "owner"


async def test_leave(
    client: httpx.AsyncClient, owner: User, trip: dict, session: AsyncSession
) -> None:
    viewer = await make_user(session)
    await add_member(session, trip["id"], viewer, "viewer")
    leave = f"{TRIPS}/{trip['id']}/leave"

    assert (await client.post(leave, headers=auth_for(viewer))).status_code == 204
    assert (await client.get(f"{TRIPS}/{trip['id']}", headers=auth_for(viewer))).status_code == 404

    owner_leave = await client.post(leave, headers=auth_for(owner))
    assert owner_leave.status_code == 400
    assert owner_leave.json()["error"]["code"] == "owner_must_transfer"
