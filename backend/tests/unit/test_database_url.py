import pytest

from app.core.config import normalize_database_url


@pytest.mark.parametrize(
    ("given", "expected"),
    [
        # Neon's connection string, exactly as the console shows it.
        (
            "postgresql://neondb_owner:pw@ep-x-pooler.ap-southeast-1.aws.neon.tech/neondb"
            "?sslmode=require&channel_binding=require",
            "postgresql+asyncpg://neondb_owner:pw@ep-x-pooler.ap-southeast-1.aws.neon.tech/neondb"
            "?ssl=require",
        ),
        ("postgres://u:p@h:5432/db", "postgresql+asyncpg://u:p@h:5432/db"),
        (
            "postgresql+asyncpg://u:p@db:5432/planterago",
            "postgresql+asyncpg://u:p@db:5432/planterago",
        ),
        (
            "postgresql+asyncpg://u:p%40x@h/db?ssl=require",
            "postgresql+asyncpg://u:p%40x@h/db?ssl=require",
        ),
    ],
)
def test_normalize_database_url(given: str, expected: str) -> None:
    assert normalize_database_url(given) == expected


def test_other_schemes_are_left_alone() -> None:
    assert normalize_database_url("mysql://u:p@h/db") == "mysql://u:p@h/db"
