import uuid
from typing import Annotated

from pydantic import BaseModel, Field, StringConstraints

from app.models import Place

# Provider place ids: Google ids are short, VIETMAP ref ids are long base64 strings.
PLACE_ID_MAX = 2000

Text200 = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=200)]


class PlaceIn(BaseModel):
    """A place picked from search, or a manual pin when google_place_id is missing.

    `google_place_id` holds the search provider's place id (Google or VIETMAP ref id); the name is
    kept for API and database compatibility."""

    google_place_id: Annotated[str, StringConstraints(max_length=PLACE_ID_MAX)] | None = None
    name: Text200
    address: Annotated[str, StringConstraints(max_length=500)] | None = None
    lat: Annotated[float, Field(ge=-90, le=90)]
    lng: Annotated[float, Field(ge=-180, le=180)]
    primary_type: Annotated[str, StringConstraints(max_length=80)] | None = None


class PlaceOut(BaseModel):
    id: uuid.UUID | None
    google_place_id: str | None
    name: str
    address: str | None
    lat: float
    lng: float
    primary_type: str | None
    rating: float | None = None
    rating_count: int | None = None
    photo_name: str | None = None


def to_place(place: Place) -> PlaceOut:
    return PlaceOut(
        id=place.id,
        google_place_id=place.google_place_id,
        name=place.name,
        address=place.address,
        lat=place.lat,
        lng=place.lng,
        primary_type=place.primary_type,
    )


class PlaceSuggestion(BaseModel):
    """A search hit without coordinates; `GET /places/details?id=` resolves it to a place."""

    google_place_id: str
    main_text: str
    secondary_text: str | None
    types: list[str]
    rating: float | None = None
    rating_count: int | None = None
    distance_km: float | None = None
