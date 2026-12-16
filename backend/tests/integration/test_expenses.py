import uuid
from datetime import UTC, datetime

import httpx
import pytest
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import User
from app.modules.media.storage import FakeStorage
from app.modules.users.service import delete_account
from tests.factories import add_member, make_user
from tests.integration.trip_helpers import TRIPS, auth_for, create_trip


@pytest.fixture
async def owner(session: AsyncSession) -> User:
    return await make_user(session, display_name="Chủ")


@pytest.fixture
async def trip(client: httpx.AsyncClient, owner: User) -> dict:
    return await create_trip(client, owner)


def url(trip: dict, suffix: str = "") -> str:
    return f"{TRIPS}/{trip['id']}/expenses{suffix}"


async def add_expense(
    client: httpx.AsyncClient,
    trip: dict,
    user: User,
    *,
    title: str = "Cà phê",
    amount_vnd: int = 50_000,
    spent_on: str = "2027-01-01",
) -> dict:
    response = await client.post(
        url(trip),
        json={"title": title, "amount_vnd": amount_vnd, "spent_on": spent_on},
        headers=auth_for(user),
    )
    assert response.status_code == 201, response.text
    return response.json()


async def test_empty_overview_set_budget_add_expenses_and_over_budget(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    empty = await client.get(url(trip), headers=auth_for(owner))
    assert empty.status_code == 200
    assert empty.json() == {
        "budget_vnd": None,
        "total_spent_vnd": 0,
        "remaining_vnd": None,
        "items": [],
    }

    with_budget = await client.put(
        url(trip, "/budget"), json={"budget_vnd": 1_000_000}, headers=auth_for(owner)
    )
    assert with_budget.status_code == 200
    assert with_budget.json()["budget_vnd"] == 1_000_000
    assert with_budget.json()["remaining_vnd"] == 1_000_000

    first = await add_expense(
        client,
        trip,
        owner,
        title="  Cọc homestay ",
        amount_vnd=600_000,
        spent_on="2026-12-20",
    )
    assert first["title"] == "Cọc homestay"
    assert first["created_by_name"] == "Chủ"

    await add_expense(
        client,
        trip,
        owner,
        title="Vé xe",
        amount_vnd=550_000,
        spent_on="2026-12-22",
    )

    overview = (await client.get(url(trip), headers=auth_for(owner))).json()
    assert [i["title"] for i in overview["items"]] == ["Vé xe", "Cọc homestay"]
    assert overview["budget_vnd"] == 1_000_000
    assert overview["total_spent_vnd"] == 1_150_000
    assert overview["remaining_vnd"] == -150_000

    cleared = await client.put(
        url(trip, "/budget"), json={"budget_vnd": None}, headers=auth_for(owner)
    )
    assert cleared.status_code == 200
    assert cleared.json()["budget_vnd"] is None
    assert cleared.json()["total_spent_vnd"] == 1_150_000
    assert cleared.json()["remaining_vnd"] is None


async def test_update_and_delete_expense(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    await client.put(url(trip, "/budget"), json={"budget_vnd": 500_000}, headers=auth_for(owner))
    item = await add_expense(
        client, trip, owner, title="Ăn sáng", amount_vnd=120_000, spent_on="2027-01-01"
    )

    updated = await client.patch(
        url(trip, f"/{item['id']}"),
        json={"title": "Bún bò", "amount_vnd": 180_000, "spent_on": "2027-01-02"},
        headers=auth_for(owner),
    )
    assert updated.status_code == 200
    assert updated.json()["title"] == "Bún bò"
    assert updated.json()["amount_vnd"] == 180_000
    assert updated.json()["spent_on"] == "2027-01-02"

    overview = (await client.get(url(trip), headers=auth_for(owner))).json()
    assert overview["total_spent_vnd"] == 180_000
    assert overview["remaining_vnd"] == 320_000

    deleted = await client.delete(url(trip, f"/{item['id']}"), headers=auth_for(owner))
    assert deleted.status_code == 204
    after = (await client.get(url(trip), headers=auth_for(owner))).json()
    assert after["items"] == []
    assert after["total_spent_vnd"] == 0
    assert after["remaining_vnd"] == 500_000


async def test_viewer_reads_but_cannot_write(
    client: httpx.AsyncClient, session: AsyncSession, trip: dict, owner: User
) -> None:
    item = await add_expense(client, trip, owner, title="Gửi xe", amount_vnd=20_000)
    viewer = await make_user(session, display_name="Xem")
    editor = await make_user(session, display_name="Lan")
    await add_member(session, uuid.UUID(trip["id"]), viewer, "viewer")
    await add_member(session, uuid.UUID(trip["id"]), editor, "editor")

    assert (await client.get(url(trip), headers=auth_for(viewer))).status_code == 200
    assert (
        await client.put(
            url(trip, "/budget"), json={"budget_vnd": 100_000}, headers=auth_for(viewer)
        )
    ).status_code == 403
    assert (
        await client.post(
            url(trip),
            json={"title": "x", "amount_vnd": 10_000, "spent_on": "2027-01-01"},
            headers=auth_for(viewer),
        )
    ).status_code == 403
    assert (
        await client.patch(
            url(trip, f"/{item['id']}"), json={"title": "y"}, headers=auth_for(viewer)
        )
    ).status_code == 403
    assert (
        await client.delete(url(trip, f"/{item['id']}"), headers=auth_for(viewer))
    ).status_code == 403

    assert (
        await client.put(
            url(trip, "/budget"), json={"budget_vnd": 300_000}, headers=auth_for(editor)
        )
    ).status_code == 200
    created = await add_expense(client, trip, editor, title="Nước suối", amount_vnd=30_000)
    assert created["created_by_name"] == "Lan"
    assert (
        await client.patch(
            url(trip, f"/{created['id']}"), json={"amount_vnd": 40_000}, headers=auth_for(editor)
        )
    ).status_code == 200
    assert (
        await client.delete(url(trip, f"/{created['id']}"), headers=auth_for(editor))
    ).status_code == 204


async def test_stranger_other_trip_and_validation(
    client: httpx.AsyncClient, session: AsyncSession, trip: dict, owner: User
) -> None:
    stranger = await make_user(session)
    assert (await client.get(url(trip), headers=auth_for(stranger))).status_code == 404

    other = await create_trip(client, owner, name="Khác")
    other_item = await add_expense(client, other, owner)
    assert (
        await client.patch(
            url(trip, f"/{other_item['id']}"), json={"title": "Đổi"}, headers=auth_for(owner)
        )
    ).status_code == 404
    assert (
        await client.delete(url(trip, f"/{other_item['id']}"), headers=auth_for(owner))
    ).status_code == 404
    assert (
        await client.patch(
            url(trip, f"/{uuid.uuid4()}"), json={"title": "Đổi"}, headers=auth_for(owner)
        )
    ).status_code == 404

    blank = await client.post(
        url(trip),
        json={"title": "   ", "amount_vnd": 10_000, "spent_on": "2027-01-01"},
        headers=auth_for(owner),
    )
    assert blank.status_code == 422
    zero = await client.post(
        url(trip),
        json={"title": "Mua quà", "amount_vnd": 0, "spent_on": "2027-01-01"},
        headers=auth_for(owner),
    )
    assert zero.status_code == 422
    negative = await client.post(
        url(trip),
        json={"title": "Mua quà", "amount_vnd": -10, "spent_on": "2027-01-01"},
        headers=auth_for(owner),
    )
    assert negative.status_code == 422
    bad_budget = await client.put(
        url(trip, "/budget"), json={"budget_vnd": -1}, headers=auth_for(owner)
    )
    assert bad_budget.status_code == 422

    item = await add_expense(client, trip, owner)
    null_title = await client.patch(
        url(trip, f"/{item['id']}"), json={"title": None}, headers=auth_for(owner)
    )
    assert null_title.status_code == 422


async def test_deleted_creator_keeps_expense_with_placeholder_name(
    client: httpx.AsyncClient, session: AsyncSession, trip: dict, owner: User
) -> None:
    editor = await make_user(session, display_name="Sắp xoá")
    await add_member(session, uuid.UUID(trip["id"]), editor, "editor")
    await add_expense(client, trip, editor, title="Thuê xe máy", amount_vnd=150_000)

    await delete_account(session, editor, FakeStorage("https://media.planterago.test"))

    overview = (await client.get(url(trip), headers=auth_for(owner))).json()
    assert overview["total_spent_vnd"] == 150_000
    assert [(i["title"], i["created_by_name"]) for i in overview["items"]] == [
        ("Thuê xe máy", "Người dùng đã xoá")
    ]


async def test_changes_feed_flags_expense_and_packing_updates(
    client: httpx.AsyncClient, trip: dict, owner: User
) -> None:
    async def fetch_changes(since: str) -> dict:
        res = await client.get(
            f"{TRIPS}/{trip['id']}/changes",
            params={"since": since},
            headers=auth_for(owner),
        )
        assert res.status_code == 200, res.text
        return res.json()

    t0 = (await fetch_changes(datetime.now(UTC).isoformat()))["server_time"]
    quiet = await fetch_changes(t0)
    assert quiet["expenses_changed"] is False
    assert quiet["packing_changed"] is False

    await client.put(url(trip, "/budget"), json={"budget_vnd": 2_000_000}, headers=auth_for(owner))
    after_budget = await fetch_changes(quiet["server_time"])
    assert after_budget["expenses_changed"] is True
    assert after_budget["packing_changed"] is False

    expense = await add_expense(client, trip, owner, title="Ăn tối", amount_vnd=250_000)
    after_expense = await fetch_changes(after_budget["server_time"])
    assert after_expense["expenses_changed"] is True
    assert after_expense["packing_changed"] is False

    await client.delete(url(trip, f"/{expense['id']}"), headers=auth_for(owner))
    after_delete = await fetch_changes(after_expense["server_time"])
    assert after_delete["expenses_changed"] is True
    assert after_delete["packing_changed"] is False

    packing = await client.post(
        f"{TRIPS}/{trip['id']}/packing", json={"title": "Đèn pin"}, headers=auth_for(owner)
    )
    assert packing.status_code == 201
    after_packing = await fetch_changes(after_delete["server_time"])
    assert after_packing["packing_changed"] is True
    assert after_packing["expenses_changed"] is False

    after_idle = await fetch_changes(after_packing["server_time"])
    assert after_idle["expenses_changed"] is False
    assert after_idle["packing_changed"] is False
