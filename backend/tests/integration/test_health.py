import httpx
import pytest
from fastapi import FastAPI
from pydantic import BaseModel

from app.core.config import ConfigError
from app.core.errors import AppError
from tests.conftest import client_for, make_settings


async def test_health_returns_version(client: httpx.AsyncClient) -> None:
    response = await client.get("/api/v1/health")

    assert response.status_code == 200
    assert response.json() == {"status": "ok", "version": "test-sha"}


async def test_app_error_shape(app: FastAPI) -> None:
    async def boom() -> None:
        raise AppError("x_code", "Lỗi thử", 418)

    app.add_api_route("/test/boom", boom)
    async with client_for(app) as c:
        response = await c.get("/test/boom")

    assert response.status_code == 418
    assert response.json() == {"error": {"code": "x_code", "message": "Lỗi thử"}}


async def test_app_error_extra_is_merged(app: FastAPI) -> None:
    async def conflict() -> None:
        raise AppError("version_conflict", "Có người vừa sửa", 409, {"current": {"version": 2}})

    app.add_api_route("/test/conflict", conflict)
    async with client_for(app) as c:
        response = await c.get("/test/conflict")

    assert response.status_code == 409
    assert response.json()["error"]["current"] == {"version": 2}


async def test_validation_error_shape(app: FastAPI) -> None:
    class Body(BaseModel):
        name: str

    async def echo(body: Body) -> dict[str, str]:
        return {"name": body.name}

    app.add_api_route("/test/echo", echo, methods=["POST"])
    async with client_for(app) as c:
        response = await c.post("/test/echo", json={"wrong": 1})

    assert response.status_code == 422
    error = response.json()["error"]
    assert error["code"] == "validation_error"
    assert error["message"] == "Dữ liệu gửi lên không hợp lệ"


async def test_unknown_route_uses_error_shape(client: httpx.AsyncClient) -> None:
    response = await client.get("/api/v1/does-not-exist")

    assert response.status_code == 404
    assert response.json()["error"]["code"] == "not_found"


def test_prod_refuses_fake_providers() -> None:
    with pytest.raises(ValueError, match="EMAIL_PROVIDER"):
        make_settings(app_env="prod", email_provider="fake")


def test_config_error_names_missing_variable() -> None:
    with pytest.raises(ConfigError, match="JWT_SECRET"):
        make_settings(jwt_secret="too-short")


def test_settings_accept_neon_connection_string() -> None:
    settings = make_settings(
        database_url="postgresql://u:p@ep-x.neon.tech/neondb?sslmode=require&channel_binding=require"
    )

    assert settings.database_url == "postgresql+asyncpg://u:p@ep-x.neon.tech/neondb?ssl=require"


@pytest.mark.parametrize(
    ("trust", "headers", "expected"),
    [
        (False, {"x-real-ip": "203.0.113.7"}, "127.0.0.1"),
        (True, {"x-real-ip": "203.0.113.7", "x-forwarded-for": "198.51.100.1"}, "203.0.113.7"),
        (True, {"x-forwarded-for": "198.51.100.1, 10.0.0.1"}, "198.51.100.1"),
        (True, {}, "127.0.0.1"),
    ],
)
async def test_client_ip_honours_proxy_headers_only_when_trusted(
    trust: bool, headers: dict[str, str], expected: str
) -> None:
    from fastapi import Request

    from app.core.deps import client_ip
    from app.main import create_app

    app = create_app(make_settings(trust_proxy_headers=trust))

    async def ip(request: Request) -> dict[str, str]:
        return {"ip": client_ip(request)}

    app.add_api_route("/test/ip", ip)
    transport = httpx.ASGITransport(app=app, client=("127.0.0.1", 1234))
    async with httpx.AsyncClient(transport=transport, base_url="http://t") as c:
        response = await c.get("/test/ip", headers=headers)

    assert response.json() == {"ip": expected}
