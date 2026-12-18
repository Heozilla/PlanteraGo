import re
import uuid
from datetime import date, datetime, time
from typing import Annotated, Any, Literal

from pydantic import (
    AwareDatetime,
    BaseModel,
    BeforeValidator,
    ConfigDict,
    Field,
    PlainSerializer,
    StringConstraints,
    model_validator,
)

from app.modules.places.schemas import PlaceIn, PlaceOut
from app.modules.trips.schemas import TripOut

_HHMM = re.compile(r"^([01]\d|2[0-3]):([0-5]\d)$")


def _parse_hhmm(value: Any) -> Any:
    if isinstance(value, str):
        match = _HHMM.match(value)
        if not match:
            raise ValueError("time must be HH:MM (00:00-23:59)")
        return time(int(match[1]), int(match[2]))
    return value


HHMM = Annotated[
    time,
    BeforeValidator(_parse_hhmm),
    PlainSerializer(lambda t: t.strftime("%H:%M"), return_type=str),
]
Kind = Literal["sightseeing", "food", "transport", "stay", "other"]
Title = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=120)]
Note = Annotated[str, StringConstraints(strip_whitespace=True, max_length=2000)]
Cost = Annotated[int, Field(ge=0, le=10**12)]


def _check_times(start: time | None, end: time | None) -> None:
    if start is not None and end is not None and end < start:
        raise ValueError("end_time must not be before start_time")


class ItemCreate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    day: date
    start_time: HHMM
    end_time: HHMM | None = None
    kind: Kind
    title: Title
    place: PlaceIn | None = None
    note: Note | None = None
    est_cost_vnd: Cost | None = None

    @model_validator(mode="after")
    def _times(self) -> "ItemCreate":
        _check_times(self.start_time, self.end_time)
        return self


class ItemUpdate(BaseModel):
    """Only the fields sent change; optional ones (end_time, place, note, cost) accept null."""

    model_config = ConfigDict(extra="forbid")

    version: int
    day: date | None = None
    start_time: HHMM | None = None
    end_time: HHMM | None = None
    kind: Kind | None = None
    title: Title | None = None
    place: PlaceIn | None = None
    note: Note | None = None
    est_cost_vnd: Cost | None = None


class ItemOut(BaseModel):
    id: uuid.UUID
    day: date
    start_time: HHMM
    end_time: HHMM | None
    kind: str
    title: str
    place: PlaceOut | None
    note: str | None
    est_cost_vnd: int | None
    created_by_name: str
    version: int
    updated_at: datetime


class ChangesOut(BaseModel):
    """Everything that changed after `since`; poll again with `since=server_time`."""

    server_time: datetime
    trip: TripOut | None
    items: list[ItemOut]
    deleted_item_ids: list[uuid.UUID]
    members_changed: bool
    expenses_changed: bool
    packing_changed: bool
    journal_changed: bool = False


Since = AwareDatetime
