import hashlib
import logging

from fastapi import APIRouter, BackgroundTasks, Request, Response

from app.core import rate_limit
from app.core.db import DbSession
from app.core.deps import CurrentUser, client_ip
from app.modules.auth import service
from app.modules.auth.email import EmailSender, Mailer
from app.modules.auth.google import Verifier
from app.modules.auth.schemas import (
    Accepted,
    ForgotIn,
    GoogleIn,
    LoginIn,
    PasswordChangeIn,
    RefreshIn,
    RegisterIn,
    ResetIn,
    TokenPair,
)
from app.modules.media.storage import Storage

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/auth", tags=["auth"])

# Per-IP limits allow a class on one Wi-Fi or a mobile carrier NAT (many people, one IP).
SHARED_IP_LIMIT = 60


@router.post("/register", status_code=201)
async def register(body: RegisterIn, request: Request, session: DbSession) -> TokenPair:
    await rate_limit.hit(
        session, f"register:ip:{client_ip(request)}", limit=SHARED_IP_LIMIT, window_seconds=60
    )
    return await service.register(
        session,
        request.app.state.settings,
        email=body.email,
        password=body.password,
        display_name=body.display_name,
    )


@router.post("/login")
async def login(body: LoginIn, request: Request, session: DbSession, storage: Storage) -> TokenPair:
    await rate_limit.hit(
        session, f"login:ip:{client_ip(request)}", limit=SHARED_IP_LIMIT, window_seconds=60
    )
    # Password guessing is limited per account, so a shared IP does not lock out a whole class.
    email_key = hashlib.sha256(body.email.encode()).hexdigest()
    await rate_limit.hit(session, f"login:email:{email_key}", limit=10, window_seconds=15 * 60)
    return await service.login(
        session,
        request.app.state.settings,
        email=body.email,
        password=body.password,
        storage=storage,
    )


@router.post("/google")
async def google(
    body: GoogleIn, request: Request, session: DbSession, verifier: Verifier, storage: Storage
) -> TokenPair:
    await rate_limit.hit(
        session, f"google:ip:{client_ip(request)}", limit=SHARED_IP_LIMIT, window_seconds=60
    )
    return await service.google_sign_in(
        session, request.app.state.settings, verifier, body.id_token, storage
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


FORGOT_ACCEPTED = "Nếu email này đã đăng ký, mã khôi phục sẽ được gửi tới email trong ít phút"
RESET_SUBJECT = "Mã khôi phục mật khẩu PlanteraGo"


@router.post("/password/forgot", status_code=202)
async def forgot_password(
    body: ForgotIn,
    request: Request,
    session: DbSession,
    mailer: Mailer,
    background: BackgroundTasks,
) -> Accepted:
    # Same limits, response and timing whether or not the email exists.
    email_key = hashlib.sha256(body.email.encode()).hexdigest()
    await rate_limit.hit(
        session, f"forgot:ip:{client_ip(request)}", limit=SHARED_IP_LIMIT, window_seconds=15 * 60
    )
    await rate_limit.hit(session, f"forgot:email:{email_key}", limit=3, window_seconds=15 * 60)
    code = await service.request_password_reset(session, body.email)
    if code is not None:
        # Sent after the response, so its duration does not reveal that the account exists.
        background.add_task(_send_reset_code, mailer, body.email, code)
    return Accepted(message=FORGOT_ACCEPTED)


async def _send_reset_code(mailer: EmailSender, to: str, code: str) -> None:
    minutes = service.RESET_CODE_MINUTES
    text = (
        f"Mã khôi phục mật khẩu PlanteraGo của bạn là: {code}\n\n"
        f"Mã có hiệu lực trong {minutes} phút. "
        "Nếu bạn không yêu cầu đặt lại mật khẩu, hãy bỏ qua email này."
    )
    html = (
        "<p>Mã khôi phục mật khẩu PlanteraGo của bạn là:</p>"
        f'<p style="font-size:28px;font-weight:bold;letter-spacing:6px">{code}</p>'
        f"<p>Mã có hiệu lực trong {minutes} phút. "
        "Nếu bạn không yêu cầu đặt lại mật khẩu, hãy bỏ qua email này.</p>"
    )
    try:
        await mailer.send(to, RESET_SUBJECT, text, html)
    except Exception:
        logger.exception("sending password reset email failed")


@router.post("/password/reset", status_code=204)
async def reset_password(body: ResetIn, request: Request, session: DbSession) -> Response:
    await rate_limit.hit(
        session, f"reset:ip:{client_ip(request)}", limit=SHARED_IP_LIMIT, window_seconds=60
    )
    await service.reset_password(
        session, email=body.email, code=body.code, new_password=body.new_password
    )
    return Response(status_code=204)


@router.post("/refresh")
async def refresh(
    body: RefreshIn, request: Request, session: DbSession, storage: Storage
) -> TokenPair:
    return await service.rotate_refresh(
        session, request.app.state.settings, body.refresh_token, storage
    )


@router.post("/logout", status_code=204)
async def logout(body: RefreshIn, user: CurrentUser, session: DbSession) -> Response:
    await service.logout(session, user, body.refresh_token)
    return Response(status_code=204)
