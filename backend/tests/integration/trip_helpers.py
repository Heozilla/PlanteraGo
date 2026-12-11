"""Shared helpers for trip tests."""

from datetime import timedelta

import httpx

from app.core.security import create_access_token
from app.models import User
from tests.conftest import TEST_JWT_SECRET

TRIPS = "/api/v1/trips"


def auth_for(user: User) -> dict[str, str]:
    token = create_access_token(user.id, TEST_JWT_SECRET, timedelta(minutes=5))
    return {"Authorization": f"Bearer {token}"}


def trip_body(**overrides: object) -> dict:
    body: dict = {
        "name": "Đà Lạt cuối tuần",
        "province_code": "68",
        "start_date": "2027-01-01",
        "end_date": "2027-01-03",
        "destination": None,
        "cover_key": None,
    }
    body.update(overrides)
    return body


async def create_trip(client: httpx.AsyncClient, owner: User, **overrides: object) -> dict:
    response = await client.post(TRIPS, json=trip_body(**overrides), headers=auth_for(owner))
    assert response.status_code == 201, response.text
    return response.json()
