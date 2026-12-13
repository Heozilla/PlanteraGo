"""Application settings, read from environment variables (and an optional .env file).

Missing or invalid variables stop the app at startup with a message that names them.
"""

from typing import Any, Literal
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit

from pydantic import Field, SecretStr, ValidationError, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

AppEnv = Literal["dev", "test", "prod"]


class ConfigError(ValueError):
    """Raised when the environment does not provide a valid configuration."""


# libpq options asyncpg does not understand; `sslmode` is renamed to asyncpg's `ssl`.
_DROPPED_QUERY_KEYS = {"channel_binding"}


def normalize_database_url(url: str) -> str:
    """Accept a plain libpq URL (as Neon shows it) and turn it into an asyncpg one.

    `postgres://` / `postgresql://` become `postgresql+asyncpg://`, `sslmode=` becomes `ssl=`,
    and `channel_binding=` is dropped. Other URLs are returned unchanged.
    """
    for prefix in ("postgres://", "postgresql://"):
        if url.startswith(prefix):
            url = "postgresql+asyncpg://" + url[len(prefix) :]
            break
    parts = urlsplit(url)
    if not parts.query:
        return url
    query = [
        ("ssl" if key == "sslmode" else key, value)
        for key, value in parse_qsl(parts.query, keep_blank_values=True)
        if key not in _DROPPED_QUERY_KEYS
    ]
    return urlunsplit(parts._replace(query=urlencode(query)))


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    app_env: AppEnv
    database_url: str
    app_version: str = "dev"
    log_level: Literal["DEBUG", "INFO", "WARNING", "ERROR"] = "INFO"
    timezone: str = "Asia/Ho_Chi_Minh"

    # Auth
    jwt_secret: SecretStr = Field(min_length=32)
    access_token_minutes: int = Field(default=15, ge=1, le=60)
    refresh_token_days: int = Field(default=30, ge=1, le=90)
    google_client_ids: list[str] = []
    # Web OAuth client for the "Sign in with Google" button on /delete-account (optional).
    google_web_client_id: str | None = None

    # Public web (invite links, privacy, account deletion pages)
    public_web_url: str = "http://localhost:8000"

    # Behind a platform proxy that sets X-Real-IP / X-Forwarded-For itself (Vercel), take the
    # client IP from those headers. Never enable it where clients can reach the app directly.
    trust_proxy_headers: bool = False

    # Providers ("fake" is for dev/test only)
    email_provider: Literal["fake", "smtp", "resend"] = "fake"
    storage_provider: Literal["fake", "r2"] = "fake"
    places_provider: Literal["fake", "google", "vietmap"] = "fake"
    routes_provider: Literal["fake", "google", "vietmap"] = "fake"

    mail_from: str = "PlanteraGo <no-reply@planterago.local>"
    smtp_host: str | None = None
    smtp_port: int = 587
    smtp_username: str | None = None
    smtp_password: SecretStr | None = None
    resend_api_key: SecretStr | None = None

    r2_account_id: str | None = None
    r2_access_key_id: str | None = None
    r2_secret_access_key: SecretStr | None = None
    r2_bucket: str | None = None
    r2_public_base_url: str | None = None

    google_server_key: SecretStr | None = None
    # VIETMAP Maps API service key (backend only; the app uses a separate tilemap key).
    vietmap_api_key: SecretStr | None = None

    # Daily per-user limits on paid Google APIs (cache hits are not counted)
    quota_places_per_day: int = Field(default=300, ge=1)
    quota_routes_per_day: int = Field(default=100, ge=1)

    @field_validator("database_url", mode="before")
    @classmethod
    def _normalize_database_url(cls, value: object) -> object:
        return normalize_database_url(value) if isinstance(value, str) else value

    @field_validator("database_url")
    @classmethod
    def _require_asyncpg(cls, value: str) -> str:
        if not value.startswith("postgresql+asyncpg://"):
            raise ValueError("must start with postgresql+asyncpg://")
        return value

    @field_validator("public_web_url")
    @classmethod
    def _strip_trailing_slash(cls, value: str) -> str:
        return value.rstrip("/")

    @model_validator(mode="after")
    def _email_provider_credentials(self) -> "Settings":
        if self.email_provider == "smtp" and not self.smtp_host:
            raise ValueError("SMTP_HOST is required when EMAIL_PROVIDER=smtp")
        if self.email_provider == "resend" and self.resend_api_key is None:
            raise ValueError("RESEND_API_KEY is required when EMAIL_PROVIDER=resend")
        return self

    @model_validator(mode="after")
    def _storage_provider_credentials(self) -> "Settings":
        if self.storage_provider != "r2":
            return self
        missing = [
            name.upper()
            for name in (
                "r2_account_id",
                "r2_access_key_id",
                "r2_secret_access_key",
                "r2_bucket",
                "r2_public_base_url",
            )
            if not getattr(self, name)
        ]
        if missing:
            raise ValueError("required when STORAGE_PROVIDER=r2: " + ", ".join(missing))
        return self

    @model_validator(mode="after")
    def _web_client_id_accepted(self) -> "Settings":
        if self.google_web_client_id and self.google_web_client_id not in self.google_client_ids:
            raise ValueError("GOOGLE_WEB_CLIENT_ID must also be listed in GOOGLE_CLIENT_IDS")
        return self

    @model_validator(mode="after")
    def _google_maps_key(self) -> "Settings":
        if "google" in (self.places_provider, self.routes_provider) and not self.google_server_key:
            raise ValueError(
                "GOOGLE_SERVER_KEY is required when PLACES_PROVIDER or ROUTES_PROVIDER=google"
            )
        if "vietmap" in (self.places_provider, self.routes_provider) and not self.vietmap_api_key:
            raise ValueError(
                "VIETMAP_API_KEY is required when PLACES_PROVIDER or ROUTES_PROVIDER=vietmap"
            )
        return self

    @model_validator(mode="after")
    def _no_fakes_in_prod(self) -> "Settings":
        if self.app_env != "prod":
            return self
        fakes = [
            name.upper()
            for name in ("email_provider", "storage_provider", "places_provider", "routes_provider")
            if getattr(self, name) == "fake"
        ]
        if fakes:
            raise ValueError("fake providers are not allowed in prod: " + ", ".join(fakes))
        return self


def load_settings(**overrides: Any) -> Settings:
    """Build Settings, turning pydantic's error into one readable ConfigError."""
    try:
        return Settings(**overrides)
    except ValidationError as exc:
        missing: list[str] = []
        invalid: list[str] = []
        for error in exc.errors():
            name = ".".join(str(part) for part in error["loc"]).upper()
            if error["type"] == "missing":
                missing.append(name)
            else:
                invalid.append(f"{name} ({error['msg']})" if name else error["msg"])
        parts = []
        if missing:
            parts.append("missing required environment variable(s): " + ", ".join(missing))
        if invalid:
            parts.append("invalid environment variable(s): " + ", ".join(invalid))
        raise ConfigError("; ".join(parts)) from None
