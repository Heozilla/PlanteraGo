"""Application factory.

Run with `uv run uvicorn app.main:app --reload --port 8000`. `app` is built lazily on first
access, so importing this module (e.g. in tests) does not need environment variables.
"""

from typing import Any

from fastapi import APIRouter, FastAPI

from app.api.health import router as health_router
from app.core.config import Settings, load_settings
from app.core.db import create_engine, create_sessionmaker
from app.core.errors import register_error_handlers

API_V1_PREFIX = "/api/v1"


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or load_settings()
    app = FastAPI(title="PlanteraGo API", version=settings.app_version)
    app.state.settings = settings
    app.state.engine = create_engine(settings)
    app.state.sessionmaker = create_sessionmaker(app.state.engine)

    register_error_handlers(app)

    api = APIRouter(prefix=API_V1_PREFIX)
    api.include_router(health_router)
    app.include_router(api)
    return app


def __getattr__(name: str) -> Any:
    if name == "app":
        return create_app()
    raise AttributeError(name)
