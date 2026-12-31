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
from app.core.logging import configure_logging
from app.modules.auth.router import router as auth_router
from app.modules.expenses.router import router as expenses_router
from app.modules.invites.router import router as invites_router
from app.modules.itinerary.router import router as itinerary_router
from app.modules.journal.router import router as journal_router
from app.modules.media.router import router as media_router
from app.modules.packing.router import router as packing_router
from app.modules.places.router import router as places_router
from app.modules.routes.router import router as routes_router
from app.modules.safety.router import router as safety_router
from app.modules.trips.router import router as trips_router
from app.modules.users.router import router as users_router
from app.web.router import router as web_router

API_V1_PREFIX = "/api/v1"


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or load_settings()
    configure_logging(settings.log_level)
    app = FastAPI(title="PlanteraGo API", version=settings.app_version)
    app.state.settings = settings
    app.state.engine = create_engine(settings)
    app.state.sessionmaker = create_sessionmaker(app.state.engine)

    register_error_handlers(app)

    api = APIRouter(prefix=API_V1_PREFIX)
    api.include_router(health_router)
    api.include_router(auth_router)
    api.include_router(users_router)
    api.include_router(media_router)
    api.include_router(trips_router)
    api.include_router(invites_router)
    api.include_router(itinerary_router)
    api.include_router(packing_router)
    api.include_router(expenses_router)
    api.include_router(journal_router)
    api.include_router(places_router)
    api.include_router(routes_router)
    api.include_router(safety_router)
    app.include_router(api)
    app.include_router(web_router)
    return app


def __getattr__(name: str) -> Any:
    if name == "app":
        return create_app()
    raise AttributeError(name)
