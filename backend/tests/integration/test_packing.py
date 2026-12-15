import uuid

import httpx
import pytest
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import User
from tests.factories import add_member, make_user
from tests.integration.trip_helpers import TRIPS, auth_for, create_trip


@pytest.fixture
async def owner(session: AsyncSession) -> User:
    return await make_user(session, display_name="Chủ")


@pytest.fixture
async def trip(client: httpx.AsyncClient, owner: User) -> dict:
    return await create_trip(client, owner)


def url(trip: dict, suffix: str = "") -> str:
    return f"{TRIPS}/{trip['id']}/packing{suffix}"


async def add(client: httpx.AsyncClient, trip: dict, user: User, title: str) -> dict:
    response = await client.post(url(trip), json={"title": title}, headers=auth_for(user))
    assert response.status_code == 201, response.text
    return response.json()


async def test_add_tick_untick_and_list_in_order(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    first = await add(client, trip, owner, "  Kem chống nắng ")
    await add(client, trip, owner, "Sạc dự phòng")
    assert first["title"] == "Kem chống nắng"
    assert first["checked"] is False
    assert first["created_by_name"] == "Chủ"

    ticked = await client.patch(
        url(trip, f"/{first['id']}"), json={"checked": True}, headers=auth_for(owner)
    )
    assert ticked.status_code == 200
    assert ticked.json()["checked"] is True
    assert ticked.json()["checked_by_name"] == "Chủ"

    listed = (await client.get(url(trip), headers=auth_for(owner))).json()
    assert [i["title"] for i in listed] == ["Kem chống nắng", "Sạc dự phòng"]
    assert listed[0]["checked"] is True

    unticked = await client.patch(
        url(trip, f"/{first['id']}"), json={"checked": False}, headers=auth_for(owner)
    )
    assert unticked.json()["checked"] is False
    assert unticked.json()["checked_by_name"] is None


async def test_rename_and_delete(client: httpx.AsyncClient, trip: dict, owner: User) -> None:
    item = await add(client, trip, owner, "Áo mưa")
    renamed = await client.patch(
        url(trip, f"/{item['id']}"), json={"title": "Áo mưa bộ"}, headers=auth_for(owner)
    )
    assert renamed.json()["title"] == "Áo mưa bộ"

    deleted = await client.delete(url(trip, f"/{item['id']}"), headers=auth_for(owner))
    assert deleted.status_code == 204
    assert (await client.get(url(trip), headers=auth_for(owner))).json() == []


async def test_viewer_reads_but_cannot_write(
    client: httpx.AsyncClient, session: AsyncSession, trip: dict, owner: User
) -> None:
    item = await add(client, trip, owner, "Mũ")
    viewer = await make_user(session, display_name="Xem")
    await add_member(session, uuid.UUID(trip["id"]), viewer, "viewer")

    assert (await client.get(url(trip), headers=auth_for(viewer))).status_code == 200
    assert (
        await client.post(url(trip), json={"title": "x"}, headers=auth_for(viewer))
    ).status_code == 403
    assert (
        await client.patch(
            url(trip, f"/{item['id']}"), json={"checked": True}, headers=auth_for(viewer)
        )
    ).status_code == 403


async def test_editor_ticks_and_name_shows(
    client: httpx.AsyncClient, session: AsyncSession, trip: dict, owner: User
) -> None:
    item = await add(client, trip, owner, "Thuốc say xe")
    editor = await make_user(session, display_name="Lan")
    await add_member(session, uuid.UUID(trip["id"]), editor, "editor")

    ticked = await client.patch(
        url(trip, f"/{item['id']}"), json={"checked": True}, headers=auth_for(editor)
    )
    assert ticked.json()["checked_by_name"] == "Lan"


async def test_stranger_gets_404_and_validation(
    client: httpx.AsyncClient, session: AsyncSession, trip: dict, owner: User
) -> None:
    stranger = await make_user(session)
    assert (await client.get(url(trip), headers=auth_for(stranger))).status_code == 404
    blank = await client.post(url(trip), json={"title": "   "}, headers=auth_for(owner))
    assert blank.status_code == 422
    missing = await client.patch(
        url(trip, f"/{uuid.uuid4()}"), json={"checked": True}, headers=auth_for(owner)
    )
    assert missing.status_code == 404


async def test_item_from_another_trip_is_not_found(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    other = await create_trip(client, owner, name="Khác")
    item = await add(client, other, owner, "Ô")
    response = await client.delete(url(trip, f"/{item['id']}"), headers=auth_for(owner))
    assert response.status_code == 404
