import uuid
from datetime import date, datetime
from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, StringConstraints

from app.modules.places.schemas import PlaceIn, PlaceOut

TripName = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=80)]
ProvinceCode = Annotated[str, StringConstraints(min_length=1, max_length=2)]
MediaKey = Annotated[str, StringConstraints(max_length=255)]
MAX_TRIP_DAYS = 365


class TripCreate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    name: TripName
    province_code: ProvinceCode
    start_date: date
    end_date: date
    destination: PlaceIn | None = None
    cover_key: MediaKey | None = None


class TripUpdate(BaseModel):
    """Only the fields sent change; `destination` / `cover_key` set to null clear them."""

    model_config = ConfigDict(extra="forbid")

    version: int
    name: TripName | None = None
    province_code: ProvinceCode | None = None
    start_date: date | None = None
    end_date: date | None = None
    destination: PlaceIn | None = None
    cover_key: MediaKey | None = None
    # Used from Task 9: confirm deleting itinerary items on days removed by new dates.
    confirm_delete_items: bool = False


class MemberAvatar(BaseModel):
    display_name: str
    avatar_url: str | None


class TripSummary(BaseModel):
    id: uuid.UUID
    name: str
    province_code: str
    start_date: date
    end_date: date
    cover_url: str | None
    my_role: str
    member_count: int
    member_avatars: list[MemberAvatar]


class TripOut(TripSummary):
    destination: PlaceOut | None
    owner_id: uuid.UUID
    version: int
    updated_at: datetime


class MemberOut(BaseModel):
    blocked: bool = False
    user_id: uuid.UUID
    display_name: str
    avatar_url: str | None
    role: str
    joined_at: datetime


class MemberRoleIn(BaseModel):
    """`owner` transfers ownership: the caller becomes an editor."""

    role: Literal["owner", "editor", "viewer"]
