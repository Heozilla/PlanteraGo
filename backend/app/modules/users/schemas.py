import uuid

from pydantic import BaseModel

from app.models import User


class Me(BaseModel):
    id: uuid.UUID
    email: str
    display_name: str
    avatar_url: str | None
    has_password: bool
    has_google: bool


def to_me(user: User, avatar_url: str | None = None) -> Me:
    return Me(
        id=user.id,
        email=user.email,
        display_name=user.display_name,
        avatar_url=avatar_url,
        has_password=user.password_hash is not None,
        has_google=user.google_sub is not None,
    )
