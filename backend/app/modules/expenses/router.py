from typing import Annotated

from fastapi import APIRouter, Depends, Response

from app.core import rate_limit
from app.core.db import DbSession
from app.core.deps import CurrentUser, TripAccess, require_trip_role
from app.core.terms import require_terms
from app.modules.expenses import service
from app.modules.expenses.schemas import (
    BudgetIn,
    ExpenseCreate,
    ExpenseOut,
    ExpensesOverviewOut,
    ExpenseUpdate,
)

router = APIRouter(prefix="/trips/{trip_id}/expenses", tags=["expenses"])

Viewer = Annotated[TripAccess, Depends(require_trip_role("viewer"))]
Editor = Annotated[TripAccess, Depends(require_trip_role("editor"))]


@router.get("")
async def get_expenses(access: Viewer, session: DbSession) -> ExpensesOverviewOut:
    return await service.get_overview(session, access)


@router.put("/budget", dependencies=[Depends(require_terms)])
async def update_budget(
    body: BudgetIn, access: Editor, user: CurrentUser, session: DbSession
) -> ExpensesOverviewOut:
    await rate_limit.hit(session, f"expenses_write:user:{user.id}", limit=600, window_seconds=3600)
    return await service.set_budget(session, access, body)


@router.post("", status_code=201, dependencies=[Depends(require_terms)])
async def add_expense(
    body: ExpenseCreate, access: Editor, user: CurrentUser, session: DbSession
) -> ExpenseOut:
    await rate_limit.hit(session, f"expenses_write:user:{user.id}", limit=600, window_seconds=3600)
    return await service.create_expense(session, access, user, body)


@router.patch("/{expense_id}", dependencies=[Depends(require_terms)])
async def update_expense(
    expense_id: str, body: ExpenseUpdate, access: Editor, session: DbSession
) -> ExpenseOut:
    return await service.update_expense(session, access, expense_id, body)


@router.delete("/{expense_id}", status_code=204)
async def delete_expense(expense_id: str, access: Editor, session: DbSession) -> Response:
    await service.delete_expense(session, access, expense_id)
    return Response(status_code=204)
