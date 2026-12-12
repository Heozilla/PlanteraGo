import logging

from app.core.logging import configure_logging
from app.main import create_app
from tests.conftest import make_settings


def test_app_logs_at_configured_level() -> None:
    create_app(make_settings(log_level="DEBUG"))
    logger = logging.getLogger("app")

    assert logger.getEffectiveLevel() == logging.DEBUG
    assert logger.handlers, "app logs need a handler, or INFO lines (e.g. fake emails) vanish"

    configure_logging("WARNING")
    assert logger.getEffectiveLevel() == logging.WARNING
    assert len(logger.handlers) == 1
