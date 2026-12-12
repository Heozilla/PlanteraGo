# Local backend for manual and end-to-end testing: dev database on port 5433 (see README),
# fake email/storage/Places/Routes. Not for production.
$env:APP_ENV = 'dev'
$env:DATABASE_URL = 'postgresql+asyncpg://planterago:planterago_dev_only@localhost:5433/planterago'
$env:JWT_SECRET = 'dev-only-secret-for-local-testing-0123456789'
$env:PUBLIC_WEB_URL = 'http://10.0.2.2:8000'
uv run alembic upgrade head
uv run uvicorn app.main:app --host 0.0.0.0 --port 8000
