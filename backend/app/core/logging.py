"""Send the app's own log lines (logger names under `app.`) to stderr at LOG_LEVEL.

Uvicorn configures only its own loggers, so without this INFO lines from the app, such as the
fake email sender's reset codes in development, are dropped.
"""

import logging

_HANDLER_NAME = "planterago"


def configure_logging(level: str) -> None:
    logger = logging.getLogger("app")
    logger.setLevel(level)
    if not any(h.get_name() == _HANDLER_NAME for h in logger.handlers):
        handler = logging.StreamHandler()
        handler.set_name(_HANDLER_NAME)
        handler.setFormatter(logging.Formatter("%(levelname)-8s %(name)s: %(message)s"))
        logger.addHandler(handler)
