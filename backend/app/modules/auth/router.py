from fastapi import APIRouter, Request, Response

from app.core import rate_limit
from app.core.db import DbSession
from app.core.deps import CurrentUser, client_ip
from app.modules.auth import service
from app.modules.auth.schemas import LoginIn, RefreshIn, RegisterIn, TokenPair

router = APIRouter(prefix="/auth", tags=["auth"])


@router.post("/register", status_code=201)
async def register(body: RegisterIn, request: Request, session: DbSession) -> TokenPair:
    await rate_limit.hit(session, f"register:ip:{client_ip(request)}", limit=5, window_seconds=60)
    return await service.register(
        session,
        request.app.state.settings,
        email=body.email,
        password=body.password,
        display_name=body.display_name,
    )


@router.post("/login")
async def login(body: LoginIn, request: Request, session: DbSession) -> TokenPair:
    await rate_limit.hit(session, f"login:ip:{client_ip(request)}", limit=10, window_seconds=60)
    return await service.login(
        session, request.app.state.settings, email=body.email, password=body.password
    )


@router.post("/refresh")
async def refresh(body: RefreshIn, request: Request, session: DbSession) -> TokenPair:
    return await service.rotate_refresh(session, request.app.state.settings, body.refresh_token)


@router.post("/logout", status_code=204)
async def logout(body: RefreshIn, user: CurrentUser, session: DbSession) -> Response:
    await service.logout(session, user, body.refresh_token)
    return Response(status_code=204)
