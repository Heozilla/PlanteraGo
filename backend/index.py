"""Vercel entrypoint: the FastAPI app, built once per function instance.

Settings come from the Vercel project's environment variables (see docs/deploy-vercel.md).
"""

from app.main import create_app

app = create_app()
