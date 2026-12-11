from datetime import date
from typing import Annotated

from fastapi import APIRouter, Depends, Request

from app.core.db import DbSession
from app.core.deps import CurrentUser, TripAccess, require_trip_role
from app.modules.routes import service
from app.modules.routes.client import RoutesDep, TravelMode
from app.modules.routes.service import DayRouteOut

router = APIRouter(prefix="/trips/{trip_id}", tags=["routes"])

Viewer = Annotated[TripAccess, Depends(require_trip_role("viewer"))]


@router.get("/days/{day}/route")
async def day_route(
    day: date,
    request: Request,
    access: Viewer,
    user: CurrentUser,
    session: DbSession,
    client: RoutesDep,
    mode: TravelMode = "TWO_WHEELER",
) -> DayRouteOut:
    return await service.day_route(
        session, request.app.state.settings, client, access, user, day, mode
    )
