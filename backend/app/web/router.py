"""Public web pages served by the backend: invite landing page and web account deletion.

Static pages (privacy policy, assetlinks.json) live in the repo's `web/` folder, served by Caddy.
These two need live data or a per-request CSP nonce, so they are rendered here. Every value put
into a page goes through html.escape.
"""

import html
import secrets
from datetime import date
from functools import cache
from pathlib import Path
from urllib.parse import quote, urlsplit

from fastapi import APIRouter, Request
from fastapi.responses import HTMLResponse

from app.core.db import DbSession
from app.modules.invites import service as invites

router = APIRouter(include_in_schema=False)

PLAY_URL = "https://play.google.com/store/apps/details?id=com.planterago.app"
APP_PACKAGE = "com.planterago.app"


def _open_app_url(public_web_url: str, token: str) -> str:
    """An Android intent link that opens the invite in the app, or Google Play without it.

    App Links only open the app from a browser that hands them off and after Android verified
    the domain; in-app browsers (Zalo, Messenger) never do. An explicit intent works everywhere
    Chrome handles the tap.
    """
    host = urlsplit(public_web_url).netloc
    fallback = quote(PLAY_URL, safe="")
    return (
        f"intent://{host}/j/{quote(token, safe='')}#Intent;scheme=https;package={APP_PACKAGE};"
        f"S.browser_fallback_url={fallback};end"
    )


ROLE_LABELS = {"editor": "Chỉnh sửa", "viewer": "Chỉ xem"}
_TEMPLATES = Path(__file__).parent / "templates"
_BASE_HEADERS = {
    "Cache-Control": "no-store",
    "X-Robots-Tag": "noindex",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
    "X-Frame-Options": "DENY",
}
_STATIC_CSP = (
    "default-src 'none'; style-src 'unsafe-inline'; img-src 'self' data:; "
    "base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
)


@cache
def _template(name: str) -> str:
    return (_TEMPLATES / name).read_text(encoding="utf-8")


def _fill(template: str, values: dict[str, str]) -> str:
    """Replace {{name}} placeholders; values are inserted as given (escape before calling)."""
    for name, value in values.items():
        template = template.replace("{{" + name + "}}", value)
    return template


def _page(title: str, body: str, status: int, csp: str = _STATIC_CSP) -> HTMLResponse:
    page = _fill(_template("base.html"), {"title": html.escape(title), "body": body})
    return HTMLResponse(
        page, status_code=status, headers={**_BASE_HEADERS, "Content-Security-Policy": csp}
    )


def _vn_date(value: date) -> str:
    return value.strftime("%d/%m/%Y")


@router.get("/j/{token}")
async def join_page(token: str, request: Request, session: DbSession) -> HTMLResponse:
    data = await invites.join_page_data(session, token) if len(token) <= 100 else None
    if data is None:
        body = _fill(_template("join_invalid.html"), {"play_url": PLAY_URL})
        return _page("Lời mời không còn hiệu lực", body, 404)
    preview, room_code = data
    body = _fill(
        _template("join.html"),
        {
            "trip_name": html.escape(preview.trip_name),
            "owner_name": html.escape(preview.owner_name),
            "start_date": _vn_date(preview.start_date),
            "end_date": _vn_date(preview.end_date),
            "member_count": str(preview.member_count),
            "role_label": ROLE_LABELS.get(preview.role, preview.role),
            "room_code": html.escape(room_code),
            "play_url": PLAY_URL,
            "open_app_url": html.escape(
                _open_app_url(request.app.state.settings.public_web_url, token)
            ),
        },
    )
    return _page(f"Mời tham gia {preview.trip_name}", body, 200)


_GOOGLE_BLOCK = """<div id="google">
<p class="or">hoặc</p>
<script nonce="{{nonce}}" src="https://accounts.google.com/gsi/client" async></script>
<div id="g_id_onload" data-client_id="{{client_id}}" data-callback="planteragoGoogle"
     data-auto_prompt="false" data-ux_mode="popup"></div>
<div class="g_id_signin" data-type="standard" data-text="continue_with" data-locale="vi"></div>
</div>"""


@router.get("/delete-account")
async def delete_account_page(request: Request) -> HTMLResponse:
    nonce = secrets.token_urlsafe(16)
    client_id = request.app.state.settings.google_web_client_id
    google_block = ""
    script_src = f"'nonce-{nonce}'"
    connect_src = "'self'"
    frame_src = "'none'"
    style_src = "'unsafe-inline'"
    if client_id:
        google_block = _fill(_GOOGLE_BLOCK, {"client_id": html.escape(client_id), "nonce": nonce})
        gsi = "https://accounts.google.com/gsi/"
        script_src += f" {gsi}client"
        connect_src += f" {gsi}"
        frame_src = gsi
        style_src += f" {gsi}style"
    body = _fill(
        _template("delete_account.html"),
        {
            "google_block": google_block,
            "nonce": nonce,
            "web": html.escape(request.app.state.settings.public_web_url.rstrip("/")),
        },
    )
    csp = (
        f"default-src 'none'; script-src {script_src}; connect-src {connect_src}; "
        f"frame-src {frame_src}; style-src {style_src}; img-src 'self' data:; "
        "base-uri 'none'; form-action 'self'; frame-ancestors 'none'"
    )
    return _page("Xoá tài khoản", body, 200, csp)
