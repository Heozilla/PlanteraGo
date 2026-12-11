"""Short-lived in-process cache for Places answers.

Google's terms allow caching place data only briefly, so entries live minutes, not days. Every
worker has its own cache; a miss just costs one more (quota-counted) upstream call.
"""

import time
from collections import OrderedDict
from typing import Any


class TtlCache:
    def __init__(self, ttl_seconds: float, max_entries: int = 2000) -> None:
        self.ttl = ttl_seconds
        self.max_entries = max_entries
        self._data: OrderedDict[tuple[Any, ...], tuple[float, Any]] = OrderedDict()

    def get(self, key: tuple[Any, ...]) -> Any | None:
        hit = self._data.get(key)
        if hit is None:
            return None
        expires, value = hit
        if expires < time.monotonic():
            del self._data[key]
            return None
        self._data.move_to_end(key)
        return value

    def set(self, key: tuple[Any, ...], value: Any) -> None:
        self._data[key] = (time.monotonic() + self.ttl, value)
        self._data.move_to_end(key)
        while len(self._data) > self.max_entries:
            self._data.popitem(last=False)
