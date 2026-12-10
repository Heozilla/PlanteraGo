"""Outgoing email behind a small port: SMTP, Resend, or a fake that only logs (dev/test)."""

import asyncio
import logging
import smtplib
from email.message import EmailMessage
from typing import Annotated, Protocol

import httpx
from fastapi import Depends, Request

from app.core.config import Settings

logger = logging.getLogger(__name__)

RESEND_URL = "https://api.resend.com/emails"
_TIMEOUT_SECONDS = 15.0


class EmailSendError(Exception):
    """The provider refused or could not be reached."""


class EmailSender(Protocol):
    async def send(self, to: str, subject: str, text: str, html: str | None = None) -> None: ...


class SmtpSender:
    """Plain SMTP with STARTTLS (port 587); smtplib runs in a worker thread."""

    def __init__(
        self,
        host: str,
        port: int,
        username: str | None,
        password: str | None,
        mail_from: str,
    ) -> None:
        self._host, self._port = host, port
        self._username, self._password = username, password
        self._from = mail_from

    async def send(self, to: str, subject: str, text: str, html: str | None = None) -> None:
        message = EmailMessage()
        message["From"] = self._from
        message["To"] = to
        message["Subject"] = subject
        message.set_content(text)
        if html is not None:
            message.add_alternative(html, subtype="html")
        await asyncio.to_thread(self._send_sync, message)

    def _send_sync(self, message: EmailMessage) -> None:
        try:
            with smtplib.SMTP(self._host, self._port, timeout=_TIMEOUT_SECONDS) as smtp:
                smtp.starttls()
                if self._username:
                    smtp.login(self._username, self._password or "")
                smtp.send_message(message)
        except (smtplib.SMTPException, OSError) as exc:
            raise EmailSendError(f"SMTP send failed: {exc}") from exc


class ResendSender:
    def __init__(self, api_key: str, mail_from: str) -> None:
        self._api_key = api_key
        self._from = mail_from
        # Replaced by httpx.MockTransport in tests.
        self.transport: httpx.AsyncBaseTransport | None = None

    async def send(self, to: str, subject: str, text: str, html: str | None = None) -> None:
        payload: dict[str, object] = {
            "from": self._from,
            "to": [to],
            "subject": subject,
            "text": text,
        }
        if html is not None:
            payload["html"] = html
        try:
            async with httpx.AsyncClient(
                transport=self.transport, timeout=_TIMEOUT_SECONDS
            ) as client:
                response = await client.post(
                    RESEND_URL,
                    json=payload,
                    headers={"Authorization": f"Bearer {self._api_key}"},
                )
        except httpx.HTTPError as exc:
            raise EmailSendError(f"Resend unreachable: {exc}") from exc
        if response.status_code >= 300:
            raise EmailSendError(f"Resend returned {response.status_code}: {response.text[:200]}")


class FakeSender:
    """Dev only: writes the email to the log instead of sending it."""

    async def send(self, to: str, subject: str, text: str, html: str | None = None) -> None:
        logger.info("fake email to=%s subject=%s\n%s", to, subject, text)


def build_sender(settings: Settings) -> EmailSender:
    # Settings validation already requires these credentials for each provider.
    if settings.email_provider == "smtp":
        if not settings.smtp_host:
            raise ValueError("SMTP_HOST is required when EMAIL_PROVIDER=smtp")
        return SmtpSender(
            settings.smtp_host,
            settings.smtp_port,
            settings.smtp_username,
            settings.smtp_password.get_secret_value() if settings.smtp_password else None,
            settings.mail_from,
        )
    if settings.email_provider == "resend":
        if settings.resend_api_key is None:
            raise ValueError("RESEND_API_KEY is required when EMAIL_PROVIDER=resend")
        return ResendSender(settings.resend_api_key.get_secret_value(), settings.mail_from)
    return FakeSender()


def get_email_sender(request: Request) -> EmailSender:
    """One sender per app, built on first use. Overridden in tests."""
    state = request.app.state
    sender = getattr(state, "email_sender", None)
    if sender is None:
        sender = state.email_sender = build_sender(state.settings)
    return sender


Mailer = Annotated[EmailSender, Depends(get_email_sender)]
