from fastapi import APIRouter, Request, Response

from app.core import rate_limit
from app.core.db import DbSession
from app.core.deps import CurrentUser, client_ip
from app.modules.auth import service
from app.modules.auth.google import Verifier
from app.modules.auth.schemas import (
    GoogleIn,
    LoginIn,
    PasswordChangeIn,
    RefreshIn,
    RegisterIn,
    TokenPair,
)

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


@router.post("/google")
async def google(
    body: GoogleIn, request: Request, session: DbSession, verifier: Verifier
) -> TokenPair:
    await rate_limit.hit(session, f"google:ip:{client_ip(request)}", limit=10, window_seconds=60)
    return await service.google_sign_in(
        session, request.app.state.settings, verifier, body.id_token
    )


@router.post("/password/change", status_code=204)
async def change_password(
    body: PasswordChangeIn, request: Request, user: CurrentUser, session: DbSession
) -> Response:
    await rate_limit.hit(session, f"password_change:user:{user.id}", limit=5, window_seconds=60)
    await service.change_password(
        session,
        user,
        current_password=body.current_password,
        new_password=body.new_password,
        keep_session_id=getattr(request.state, "session_id", None),
    )
    return Response(status_code=204)


@router.post("/refresh")
async def refresh(body: RefreshIn, request: Request, session: DbSession) -> TokenPair:
    return await service.rotate_refresh(session, request.app.state.settings, body.refresh_token)


@router.post("/logout", status_code=204)
async def logout(body: RefreshIn, user: CurrentUser, session: DbSession) -> Response:
    await service.logout(session, user, body.refresh_token)
    return Response(status_code=204)
