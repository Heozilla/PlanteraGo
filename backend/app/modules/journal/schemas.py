import uuid
from datetime import date, datetime
from typing import Annotated

from pydantic import BaseModel, ConfigDict, Field, Strict, StringConstraints

from app.modules.itinerary.schemas import HHMM

MemoryTime = Annotated[HHMM, Strict()]

MAX_PHOTOS = 6
Text = Annotated[str, StringConstraints(strip_whitespace=True, max_length=2000)]
PhotoKeys = Annotated[
    list[Annotated[str, StringConstraints(max_length=255)]], Field(max_length=MAX_PHOTOS)
]


class JournalCreate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    day: date
    memory_time: MemoryTime | None = None
    item_id: uuid.UUID | None = None
    text: Text = ""
    photo_keys: PhotoKeys = []


class JournalUpdate(BaseModel):
    """Only the fields sent change; `item_id` set to null unlinks the entry."""

    model_config = ConfigDict(extra="forbid")

    day: date | None = None
    memory_time: MemoryTime | None = None
    item_id: uuid.UUID | None = None
    text: Text | None = None
    photo_keys: PhotoKeys | None = None


class JournalOut(BaseModel):
    id: uuid.UUID
    day: date
    memory_time: MemoryTime
    item_id: uuid.UUID | None
    place_name: str | None
    text: str
    photo_keys: list[str]
    photo_urls: list[str]
    author_name: str
    mine: bool
    can_delete: bool
    created_at: datetime
