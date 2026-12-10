import json
from email.message import EmailMessage

import httpx
import pytest

from app.core.config import ConfigError
from app.modules.auth import email as email_module
from app.modules.auth.email import EmailSendError, ResendSender, SmtpSender, build_sender
from tests.conftest import make_settings


async def test_resend_posts_message() -> None:
    seen: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        return httpx.Response(200, json={"id": "abc"})

    sender = ResendSender("re_test_key", "PlanteraGo <no-reply@example.com>")
    sender.transport = httpx.MockTransport(handler)

    await sender.send("an@example.com", "Tiêu đề", "Nội dung", "<p>Nội dung</p>")

    (request,) = seen
    assert request.url == "https://api.resend.com/emails"
    assert request.headers["Authorization"] == "Bearer re_test_key"
    body = json.loads(request.content)
    assert body == {
        "from": "PlanteraGo <no-reply@example.com>",
        "to": ["an@example.com"],
        "subject": "Tiêu đề",
        "text": "Nội dung",
        "html": "<p>Nội dung</p>",
    }


async def test_resend_error_raises() -> None:
    sender = ResendSender("re_test_key", "no-reply@example.com")
    sender.transport = httpx.MockTransport(lambda _: httpx.Response(422, json={"message": "x"}))

    with pytest.raises(EmailSendError):
        await sender.send("an@example.com", "s", "t")


async def test_smtp_sends_with_starttls_and_login(monkeypatch: pytest.MonkeyPatch) -> None:
    calls: list[tuple] = []

    class FakeSMTP:
        def __init__(self, host: str, port: int, timeout: float) -> None:
            calls.append(("connect", host, port))

        def __enter__(self) -> "FakeSMTP":
            return self

        def __exit__(self, *exc: object) -> None:
            calls.append(("quit",))

        def starttls(self) -> None:
            calls.append(("starttls",))

        def login(self, user: str, password: str) -> None:
            calls.append(("login", user, password))

        def send_message(self, message: EmailMessage) -> None:
            calls.append(("send", message["To"], message["Subject"], message.is_multipart()))

    monkeypatch.setattr(email_module.smtplib, "SMTP", FakeSMTP)
    sender = SmtpSender("smtp.example.com", 587, "user", "pass", "no-reply@example.com")

    await sender.send("an@example.com", "Tiêu đề", "Nội dung", "<p>Nội dung</p>")

    assert calls == [
        ("connect", "smtp.example.com", 587),
        ("starttls",),
        ("login", "user", "pass"),
        ("send", "an@example.com", "Tiêu đề", True),
        ("quit",),
    ]


def test_build_sender_by_provider() -> None:
    assert isinstance(
        build_sender(make_settings(email_provider="resend", resend_api_key="re_x")), ResendSender
    )
    assert isinstance(
        build_sender(make_settings(email_provider="smtp", smtp_host="smtp.example.com")),
        SmtpSender,
    )


def test_provider_without_credentials_is_a_config_error() -> None:
    with pytest.raises(ConfigError, match="RESEND_API_KEY"):
        make_settings(email_provider="resend")
    with pytest.raises(ConfigError, match="SMTP_HOST"):
        make_settings(email_provider="smtp")
