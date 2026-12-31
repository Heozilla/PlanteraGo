import json
import re
from collections.abc import Callable

import httpx
import pytest
from fastapi import FastAPI
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import ConfigError
from app.core.terms import TERMS_VERSION
from app.models import User
from tests.conftest import BACKEND_ROOT, client_for, make_settings
from tests.factories import make_user
from tests.integration.trip_helpers import TRIPS, auth_for, create_trip

PLAY_URL = "https://play.google.com/store/apps/details?id=com.planterago.app"
WEB = BACKEND_ROOT.parent / "web"


def test_public_terms_version_matches_acceptance_api() -> None:
    terms = (WEB / "terms.html").read_text(encoding="utf-8")
    version = re.search(r"Phiên bản\s+(\d+)\b", terms)
    assert version and int(version[1]) == TERMS_VERSION


def test_public_deletion_links_resolve() -> None:
    config = json.loads((WEB / "vercel.json").read_text(encoding="utf-8"))
    assert config["cleanUrls"]
    assert any(rule["source"] == "/delete-account" for rule in config["rewrites"])
    privacy = (WEB / "privacy.html").read_text(encoding="utf-8")
    guide = (WEB / "delete-data.html").read_text(encoding="utf-8")
    assert 'href="/delete-data"' in privacy
    assert 'href="/privacy#luu-giu"' in guide and 'id="luu-giu"' in privacy
    assert 'href="/delete-account"' in guide
    assert 'href="mailto:' in guide


@pytest.fixture
async def owner(session: AsyncSession) -> User:
    return await make_user(session, display_name="Chủ <b>nhóm</b>")


async def make_invite(client: httpx.AsyncClient, owner: User, **trip: object) -> dict:
    created = await create_trip(client, owner, **trip)
    response = await client.post(
        f"{TRIPS}/{created['id']}/invites", json={"role": "viewer"}, headers=auth_for(owner)
    )
    assert response.status_code == 201
    return {"trip": created, **response.json()}


def token_path(invite: dict) -> str:
    return "/j/" + invite["link_url"].rsplit("/j/", 1)[1]


async def test_join_page_shows_trip_and_code(client: httpx.AsyncClient, owner: User) -> None:
    invite = await make_invite(client, owner, name="Đà Lạt cuối tuần")

    response = await client.get(token_path(invite))

    assert response.status_code == 200
    assert response.headers["content-type"].startswith("text/html")
    html = response.text
    assert "Đà Lạt cuối tuần" in html
    assert invite["room_code"] in html
    assert PLAY_URL in html
    assert "01/01/2027" in html and "03/01/2027" in html
    assert response.headers["cache-control"] == "no-store"
    assert "default-src 'none'" in response.headers["content-security-policy"]
    assert response.headers["x-robots-tag"] == "noindex"


async def test_join_page_opens_the_app(client: httpx.AsyncClient, owner: User) -> None:
    # Links opened in a browser that does not hand off App Links (Zalo, Messenger, or before
    # Android verified the domain) still reach the app through an explicit intent.
    invite = await make_invite(client, owner)
    token = invite["link_url"].rsplit("/j/", 1)[1]

    html = (await client.get(token_path(invite))).text

    assert (
        f'href="intent://planterago.test/j/{token}#Intent;scheme=https;package=com.planterago.app;'
    ) in html
    assert "S.browser_fallback_url=https%3A%2F%2Fplay.google.com" in html
    assert "Mở trong ứng dụng PlanteraGo" in html


async def test_join_page_invalid_token_404_friendly(client: httpx.AsyncClient, owner: User) -> None:
    invite = await make_invite(client, owner)
    await client.delete(
        f"{TRIPS}/{invite['trip']['id']}/invites/{invite['id']}", headers=auth_for(owner)
    )

    for path in (token_path(invite), "/j/khong-ton-tai", "/j/" + "x" * 500):
        response = await client.get(path)
        assert response.status_code == 404, path
        assert "Lời mời không còn hiệu lực" in response.text
        assert PLAY_URL in response.text


async def test_join_page_escapes_html(client: httpx.AsyncClient, owner: User) -> None:
    invite = await make_invite(client, owner, name="<script>alert(1)</script>")

    html = (await client.get(token_path(invite))).text

    assert "<script>alert(1)</script>" not in html
    assert "&lt;script&gt;alert(1)&lt;/script&gt;" in html
    assert "<b>nhóm</b>" not in html
    assert "&lt;b&gt;nhóm&lt;/b&gt;" in html


def nonce_of(response: httpx.Response) -> str:
    match = re.search(r"'nonce-([A-Za-z0-9_-]+)'", response.headers["content-security-policy"])
    assert match
    return match[1]


async def test_delete_account_page_without_google(client: httpx.AsyncClient) -> None:
    response = await client.get("/delete-account")

    assert response.status_code == 200
    html = response.text
    assert "Xoá tài khoản" in html
    assert 'href="https://planterago.test/delete-data"' in html
    assert 'href="https://planterago.test/privacy#luu-giu"' in html
    assert "bị xoá ngay" not in html
    assert 'id="password"' in html
    assert "accounts.google.com" not in html
    assert f'nonce="{nonce_of(response)}"' in html
    assert 'var API = "/api/v1"' in html
    assert '"/auth/login"' in html
    assert 'call("DELETE", "/me"' in html


async def test_delete_account_page_with_google(app_with: Callable[..., FastAPI]) -> None:
    app = app_with(
        google_client_ids=["web-id.apps.googleusercontent.com", "android-id"],
        google_web_client_id="web-id.apps.googleusercontent.com",
    )
    async with client_for(app) as client:
        first = await client.get("/delete-account")
        second = await client.get("/delete-account")

    html = first.text
    assert 'data-client_id="web-id.apps.googleusercontent.com"' in html
    assert "https://accounts.google.com/gsi/client" in html
    assert "https://accounts.google.com" in first.headers["content-security-policy"]
    assert nonce_of(first) != nonce_of(second)


def test_web_client_id_must_be_accepted_for_sign_in() -> None:
    with pytest.raises(ConfigError, match="GOOGLE_WEB_CLIENT_ID"):
        make_settings(google_client_ids=["android-id"], google_web_client_id="web-id")
