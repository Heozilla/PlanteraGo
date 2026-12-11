import uuid
from datetime import date, datetime
from typing import Annotated, Literal

from pydantic import BaseModel, Field, StringConstraints, model_validator

DEFAULT_EXPIRY_DAYS = 7

Code = Annotated[str, StringConstraints(max_length=20)]
Token = Annotated[str, StringConstraints(max_length=100)]


class InviteCreate(BaseModel):
    role: Literal["editor", "viewer"]
    expires_in_days: Annotated[int, Field(ge=1, le=30)] = DEFAULT_EXPIRY_DAYS


class InviteOut(BaseModel):
    id: uuid.UUID
    role: str
    room_code: str
    # Only on creation: the raw link token is never stored.
    link_url: str | None
    expires_at: datetime
    use_count: int
    created_by: uuid.UUID | None


class InvitePreview(BaseModel):
    trip_id: uuid.UUID
    trip_name: str
    owner_name: str
    start_date: date
    end_date: date
    member_count: int
    role: str
    already_member: bool


class JoinIn(BaseModel):
    """Exactly one of a room code or a link token."""

    code: Code | None = None
    token: Token | None = None

    @model_validator(mode="after")
    def _exactly_one(self) -> "JoinIn":
        if (self.code is None) == (self.token is None):
            raise ValueError("send exactly one of code or token")
        return self


class JoinOut(BaseModel):
    trip_id: uuid.UUID
    role: str
