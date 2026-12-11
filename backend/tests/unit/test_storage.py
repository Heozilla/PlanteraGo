import uuid
from urllib.parse import parse_qs, urlparse

import pytest

from app.core.config import ConfigError
from app.modules.media.storage import (
    FakeStorage,
    InvalidMediaKey,
    R2Storage,
    build_storage,
    require_owned_key,
)
from tests.conftest import make_settings

R2 = {
    "storage_provider": "r2",
    "r2_account_id": "acc123",
    "r2_access_key_id": "AKIDTEST",
    "r2_secret_access_key": "secret",
    "r2_bucket": "planterago-media",
    "r2_public_base_url": "https://media.planterago.vn/",
}


def test_r2_presigned_put_signs_type_and_length() -> None:
    storage = build_storage(make_settings(**R2))
    assert isinstance(storage, R2Storage)

    url = storage.presign_put("avatars/u/a.jpg", "image/jpeg", 12345, expires_s=600)

    parsed = urlparse(url)
    assert parsed.netloc == "acc123.r2.cloudflarestorage.com"
    assert parsed.path == "/planterago-media/avatars/u/a.jpg"
    query = parse_qs(parsed.query)
    assert query["X-Amz-Expires"] == ["600"]
    signed = query["X-Amz-SignedHeaders"][0].split(";")
    assert "content-length" in signed and "content-type" in signed
    assert storage.public_url("avatars/u/a.jpg") == "https://media.planterago.vn/avatars/u/a.jpg"


async def test_r2_delete_calls_delete_object(monkeypatch: pytest.MonkeyPatch) -> None:
    storage = build_storage(make_settings(**R2))
    calls: list[dict] = []
    monkeypatch.setattr(storage._client, "delete_object", lambda **kw: calls.append(kw))

    await storage.delete("covers/u/c.jpg")

    assert calls == [{"Bucket": "planterago-media", "Key": "covers/u/c.jpg"}]


def test_r2_requires_all_settings() -> None:
    with pytest.raises(ConfigError, match="R2_BUCKET"):
        make_settings(**{**R2, "r2_bucket": None})


def test_fake_storage_is_default() -> None:
    storage = build_storage(make_settings())
    assert isinstance(storage, FakeStorage)
    assert storage.public_url("avatars/u/a.jpg").endswith("/avatars/u/a.jpg")


def test_require_owned_key() -> None:
    user_id = uuid.uuid4()
    require_owned_key(f"avatars/{user_id}/{uuid.uuid4()}.jpg", "avatar", user_id)
    require_owned_key(f"covers/{user_id}/{uuid.uuid4()}.webp", "trip_cover", user_id)
    for key, purpose in [
        (f"covers/{user_id}/x.jpg", "avatar"),
        (f"avatars/{uuid.uuid4()}/x.jpg", "avatar"),
        (f"avatars/{user_id}/../x.jpg", "avatar"),
        (f"avatars/{user_id}/", "avatar"),
        (f"avatars/{user_id}/a/b.jpg", "avatar"),
    ]:
        with pytest.raises(InvalidMediaKey):
            require_owned_key(key, purpose, user_id)
