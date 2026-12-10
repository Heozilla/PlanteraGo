import os
from collections.abc import AsyncIterator, Callable
from pathlib import Path

import httpx
import pytest
from alembic import command
from alembic.config import Config
from fastapi import FastAPI
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine

from app.core.config import Settings, load_settings
from app.main import create_app

# Integration tests run against a real PostgreSQL database.
# Local: `docker compose -f infra/docker-compose.yml up -d db` creates `planterago_test`.
TEST_DATABASE_URL = os.environ.get(
    "TEST_DATABASE_URL",
    "postgresql+asyncpg://planterago:planterago_dev_only@localhost:5432/planterago_test",
)
TEST_JWT_SECRET = "test-jwt-secret-" + "x" * 32
BACKEND_ROOT = Path(__file__).resolve().parents[1]

# Rows that belong to the schema itself (seeded by migrations); never truncated.
_KEEP_TABLES = {"alembic_version", "provinces"}


def make_settings(**overrides: object) -> Settings:
    values: dict[str, object] = {
        "app_env": "test",
        "database_url": TEST_DATABASE_URL,
        "app_version": "test-sha",
        "jwt_secret": TEST_JWT_SECRET,
        "public_web_url": "https://planterago.test",
        "_env_file": None,
    }
    values.update(overrides)
    return load_settings(**values)


def alembic_config() -> Config:
    cfg = Config(str(BACKEND_ROOT / "alembic.ini"))
    cfg.set_main_option("script_location", str(BACKEND_ROOT / "migrations"))
    cfg.attributes["database_url"] = TEST_DATABASE_URL
    return cfg


@pytest.fixture(scope="session")
def migrated_database() -> None:
    """Bring the test database to the latest schema once per test session."""
    command.upgrade(alembic_config(), "head")


@pytest.fixture
def settings() -> Settings:
    return make_settings()


@pytest.fixture
def app(migrated_database: None, settings: Settings) -> FastAPI:
    return create_app(settings)


@pytest.fixture
def app_with(migrated_database: None) -> Callable[..., FastAPI]:
    """Build an app with settings overrides, e.g. app_with(quota_places_per_day=3)."""
    return lambda **overrides: create_app(make_settings(**overrides))


def client_for(app: FastAPI) -> httpx.AsyncClient:
    return httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test")


@pytest.fixture
async def client(app: FastAPI) -> AsyncIterator[httpx.AsyncClient]:
    async with client_for(app) as c:
        yield c


@pytest.fixture
async def session(migrated_database: None) -> AsyncIterator[AsyncSession]:
    engine = create_async_engine(TEST_DATABASE_URL)
    async with async_sessionmaker(engine, expire_on_commit=False)() as s:
        yield s
    await engine.dispose()


@pytest.fixture(autouse=True)
async def _clean_database(request: pytest.FixtureRequest) -> AsyncIterator[None]:
    yield
    if "migrated_database" not in request.fixturenames:
        return
    engine = create_async_engine(TEST_DATABASE_URL)
    async with engine.begin() as conn:
        rows = await conn.execute(
            text("SELECT tablename FROM pg_tables WHERE schemaname = 'public'")
        )
        tables = [r[0] for r in rows if r[0] not in _KEEP_TABLES]
        if tables:
            quoted = ", ".join(f'"{t}"' for t in tables)
            await conn.execute(text(f"TRUNCATE {quoted} RESTART IDENTITY CASCADE"))
    await engine.dispose()
