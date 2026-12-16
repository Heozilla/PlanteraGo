"""Shared trip budget and expense log: viewers read, editors manage budget and entries."""

import uuid

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.deps import TripAccess
from app.core.errors import AppError
from app.models import Expense, User
from app.modules.expenses.schemas import (
    BudgetIn,
    ExpenseCreate,
    ExpenseOut,
    ExpensesOverviewOut,
    ExpenseUpdate,
)
from app.modules.itinerary.service import lock_trip_for_write

MAX_EXPENSES = 500
DELETED_USER_NAME = "Người dùng đã xoá"


def expense_not_found() -> AppError:
    return AppError("expense_not_found", "Không tìm thấy khoản chi này", 404)


def _to_out(expense: Expense, creator_name: str | None) -> ExpenseOut:
    return ExpenseOut(
        id=expense.id,
        title=expense.title,
        amount_vnd=expense.amount_vnd,
        spent_on=expense.spent_on,
        created_by_name=creator_name or DELETED_USER_NAME,
        created_at=expense.created_at,
    )


async def _get(session: AsyncSession, access: TripAccess, expense_id: str) -> Expense:
    try:
        eid = uuid.UUID(expense_id)
    except ValueError:
        raise expense_not_found() from None
    expense = await session.get(Expense, eid)
    if expense is None or expense.trip_id != access.trip.id:
        raise expense_not_found()
    return expense


async def get_overview(session: AsyncSession, access: TripAccess) -> ExpensesOverviewOut:
    rows = await session.execute(
        select(Expense, User.display_name)
        .outerjoin(User, User.id == Expense.created_by)
        .where(Expense.trip_id == access.trip.id)
        .order_by(Expense.spent_on.desc(), Expense.created_at.desc(), Expense.id.desc())
    )
    items = [_to_out(expense, creator_name) for expense, creator_name in rows]
    total_spent = sum(item.amount_vnd for item in items)
    budget = access.trip.budget_vnd
    remaining = (budget - total_spent) if budget is not None else None
    return ExpensesOverviewOut(
        budget_vnd=budget,
        total_spent_vnd=total_spent,
        remaining_vnd=remaining,
        items=items,
    )


async def set_budget(
    session: AsyncSession, access: TripAccess, body: BudgetIn
) -> ExpensesOverviewOut:
    trip = await lock_trip_for_write(session, access.trip.id)
    trip.budget_vnd = body.budget_vnd
    trip.expenses_changed_at = func.clock_timestamp()  # type: ignore[assignment]
    await session.commit()
    await session.refresh(trip)
    access.trip = trip
    return await get_overview(session, access)


async def create_expense(
    session: AsyncSession, access: TripAccess, user: User, body: ExpenseCreate
) -> ExpenseOut:
    trip = await lock_trip_for_write(session, access.trip.id)
    count = await session.scalar(
        select(func.count()).select_from(Expense).where(Expense.trip_id == access.trip.id)
    )
    if (count or 0) >= MAX_EXPENSES:
        raise AppError("validation_error", f"Danh sách tối đa {MAX_EXPENSES} khoản chi", 422)
    expense = Expense(
        trip_id=access.trip.id,
        title=body.title,
        amount_vnd=body.amount_vnd,
        spent_on=body.spent_on,
        created_by=user.id,
    )
    session.add(expense)
    trip.expenses_changed_at = func.clock_timestamp()  # type: ignore[assignment]
    await session.commit()
    await session.refresh(expense)
    return _to_out(expense, user.display_name)


async def update_expense(
    session: AsyncSession, access: TripAccess, expense_id: str, body: ExpenseUpdate
) -> ExpenseOut:
    trip = await lock_trip_for_write(session, access.trip.id)
    expense = await _get(session, access, expense_id)
    fields = body.model_fields_set
    for name in ("title", "amount_vnd", "spent_on"):
        if name in fields and getattr(body, name) is None:
            raise AppError("validation_error", "Thiếu thông tin bắt buộc của khoản chi", 422)
    if body.title is not None:
        expense.title = body.title
    if body.amount_vnd is not None:
        expense.amount_vnd = body.amount_vnd
    if body.spent_on is not None:
        expense.spent_on = body.spent_on
    trip.expenses_changed_at = func.clock_timestamp()  # type: ignore[assignment]
    await session.commit()
    await session.refresh(expense)
    creator_name = (
        await session.scalar(select(User.display_name).where(User.id == expense.created_by))
        if expense.created_by
        else None
    )
    return _to_out(expense, creator_name)


async def delete_expense(session: AsyncSession, access: TripAccess, expense_id: str) -> None:
    trip = await lock_trip_for_write(session, access.trip.id)
    expense = await _get(session, access, expense_id)
    await session.delete(expense)
    trip.expenses_changed_at = func.clock_timestamp()  # type: ignore[assignment]
    await session.commit()
