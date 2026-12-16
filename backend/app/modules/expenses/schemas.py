import uuid
from datetime import date, datetime
from typing import Annotated

from pydantic import BaseModel, ConfigDict, Field, StringConstraints

Title = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=120)]
Amount = Annotated[int, Field(gt=0, le=10**12)]
Budget = Annotated[int, Field(ge=0, le=10**12)]


class BudgetIn(BaseModel):
    model_config = ConfigDict(extra="forbid")

    budget_vnd: Budget | None


class ExpenseCreate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    title: Title
    amount_vnd: Amount
    spent_on: date


class ExpenseUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    title: Title | None = None
    amount_vnd: Amount | None = None
    spent_on: date | None = None


class ExpenseOut(BaseModel):
    id: uuid.UUID
    title: str
    amount_vnd: int
    spent_on: date
    created_by_name: str
    created_at: datetime


class ExpensesOverviewOut(BaseModel):
    budget_vnd: int | None
    total_spent_vnd: int
    remaining_vnd: int | None
    items: list[ExpenseOut]
