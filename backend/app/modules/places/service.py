"""Places stored because a trip or itinerary item points at them."""

from sqlalchemy.ext.asyncio import AsyncSession

from app.models import Place
from app.modules.places.schemas import PlaceIn


async def upsert_place(session: AsyncSession, data: PlaceIn) -> Place:
    """Store the place as a new row owned by the trip or item that uses it. Does not commit.

    Name, address and coordinates come from the app, so they are never shared between trips:
    a shared row keyed by google_place_id would let any user rewrite everyone's pins.
    """
    place = Place(
        google_place_id=data.google_place_id,
        name=data.name,
        address=data.address,
        lat=data.lat,
        lng=data.lng,
        primary_type=data.primary_type,
    )
    session.add(place)
    await session.flush()
    return place
