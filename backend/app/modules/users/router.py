from fastapi import APIRouter

from app.core.deps import CurrentUser
from app.modules.users.schemas import Me, to_me

router = APIRouter(tags=["users"])


@router.get("/me")
async def get_me(user: CurrentUser) -> Me:
    return to_me(user)
