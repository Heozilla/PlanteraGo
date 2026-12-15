import uuid
from datetime import datetime
from typing import Annotated

from pydantic import BaseModel, ConfigDict, StringConstraints

Title = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=120)]


class PackingCreate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    title: Title


class PackingUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    title: Title | None = None
    checked: bool | None = None


class PackingOut(BaseModel):
    id: uuid.UUID
    title: str
    checked: bool
    checked_by_name: str | None
    checked_at: datetime | None
    created_by_name: str | None
    created_at: datetime
