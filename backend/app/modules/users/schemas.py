import uuid
from datetime import datetime
from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field, StringConstraints

from app.core.terms import TERMS_VERSION
from app.models import User

DisplayName = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=60)]


class Me(BaseModel):
    id: uuid.UUID
    email: str
    display_name: str
    avatar_url: str | None
    has_password: bool
    has_google: bool
    terms_version: int
    accepted_terms_version: int | None
    terms_accepted_at: datetime | None


def to_me(user: User, avatar_url: str | None = None) -> Me:
    return Me(
        id=user.id,
        email=user.email,
        display_name=user.display_name,
        avatar_url=avatar_url,
        has_password=user.password_hash is not None,
        has_google=user.google_sub is not None,
        terms_version=TERMS_VERSION,
        accepted_terms_version=user.accepted_terms_version,
        terms_accepted_at=user.terms_accepted_at,
    )


class AcceptTermsIn(BaseModel):
    model_config = ConfigDict(extra="forbid")

    version: int = Field(strict=True, gt=0)


class MeUpdate(BaseModel):
    """Only the fields sent are changed; `avatar_key: null` removes the avatar."""

    model_config = ConfigDict(extra="forbid")

    display_name: DisplayName | None = None
    avatar_key: Annotated[str, StringConstraints(max_length=255)] | None = None


class ProvinceOut(BaseModel):
    code: str
    name: str
    slug: str


class VisitedOut(BaseModel):
    province_code: str
    source: Literal["manual", "trip"]
    trip_id: uuid.UUID | None


class DeleteMeIn(BaseModel):
    """Re-authentication: the password, or a fresh Google id_token for the same account."""

    model_config = ConfigDict(extra="forbid")

    password: Annotated[str, StringConstraints(max_length=200)] | None = None
    id_token: Annotated[str, StringConstraints(max_length=5000)] | None = None
