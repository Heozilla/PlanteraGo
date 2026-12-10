from typing import Annotated

from pydantic import AfterValidator, BaseModel, EmailStr, Field, StringConstraints

from app.modules.users.schemas import Me


def _lower(value: str) -> str:
    return value.lower()


Email = Annotated[EmailStr, AfterValidator(_lower)]
Password = Annotated[str, Field(min_length=8, max_length=128)]
DisplayName = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=60)]


class RegisterIn(BaseModel):
    email: Email
    password: Password
    display_name: DisplayName


class LoginIn(BaseModel):
    email: Email
    password: str = Field(max_length=128)


class RefreshIn(BaseModel):
    refresh_token: str = Field(min_length=1, max_length=200)


class GoogleIn(BaseModel):
    id_token: str = Field(min_length=1, max_length=4096)


class PasswordChangeIn(BaseModel):
    current_password: str | None = Field(default=None, max_length=128)
    new_password: Password


class ForgotIn(BaseModel):
    email: Email


class ResetIn(BaseModel):
    email: Email
    code: str = Field(pattern=r"^\d{6}$")
    new_password: Password


class Accepted(BaseModel):
    message: str


class TokenPair(BaseModel):
    access_token: str
    refresh_token: str
    expires_in: int
    user: Me
