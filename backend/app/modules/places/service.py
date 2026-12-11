"""Places stored because a trip or itinerary item points at them."""

from sqlalchemy import func, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import Place
from app.modules.places.schemas import PlaceIn


async def upsert_place(session: AsyncSession, data: PlaceIn) -> Place:
    """Google places are stored once (refreshed on each save); manual pins get a new row.
    Does not commit."""
    values = {
        "name": data.name,
        "address": data.address,
        "lat": data.lat,
        "lng": data.lng,
        "primary_type": data.primary_type,
    }
    if data.google_place_id is None:
        place = Place(google_place_id=None, **values)
        session.add(place)
        await session.flush()
        return place
    stmt = (
        insert(Place)
        .values(google_place_id=data.google_place_id, **values)
        .on_conflict_do_update(
            index_elements=[Place.google_place_id],
            set_={**values, "updated_at": func.now()},
        )
        .returning(Place.id)
    )
    place_id = (await session.execute(stmt)).scalar_one()
    return (
        await session.execute(
            select(Place).where(Place.id == place_id).execution_options(populate_existing=True)
        )
    ).scalar_one()
