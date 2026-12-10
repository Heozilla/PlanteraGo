import uuid
from datetime import timedelta

import jwt
import pytest

from app.core.security import (
    TokenError,
    create_access_token,
    decode_access_claims,
    decode_access_token,
    hash_password,
    hash_token,
    new_refresh_token,
    verify_password,
)

SECRET = "unit-test-secret-" + "s" * 32


def test_password_hash_roundtrip() -> None:
    hashed = hash_password("matkhau123")

    assert hashed != "matkhau123"
    assert verify_password("matkhau123", hashed)
    assert not verify_password("sai-mat-khau", hashed)


def test_access_token_roundtrip() -> None:
    user_id = uuid.uuid4()
    token = create_access_token(user_id, SECRET, timedelta(minutes=15))

    assert decode_access_token(token, SECRET) == user_id
    claims = jwt.decode(token, SECRET, algorithms=["HS256"])
    assert claims["typ"] == "access"
    assert claims["exp"] - claims["iat"] == 15 * 60


def test_access_token_carries_session_id() -> None:
    user_id, session_id = uuid.uuid4(), uuid.uuid4()
    token = create_access_token(user_id, SECRET, timedelta(minutes=1), session_id=session_id)

    claims = decode_access_claims(token, SECRET)

    assert claims.user_id == user_id
    assert claims.session_id == session_id
    assert (
        decode_access_claims(
            create_access_token(user_id, SECRET, timedelta(minutes=1)), SECRET
        ).session_id
        is None
    )


def test_expired_access_token_raises_expired() -> None:
    token = create_access_token(uuid.uuid4(), SECRET, timedelta(seconds=-1))

    with pytest.raises(TokenError) as info:
        decode_access_token(token, SECRET)
    assert info.value.expired is True


def test_tampered_token_raises_invalid() -> None:
    token = create_access_token(uuid.uuid4(), SECRET, timedelta(minutes=1))

    with pytest.raises(TokenError) as info:
        decode_access_token(token, "another-secret-" + "z" * 32)
    assert info.value.expired is False


def test_refresh_token_is_random_and_hash_is_stable() -> None:
    a, b = new_refresh_token(), new_refresh_token()

    assert a != b
    assert len(a) >= 40
    assert hash_token(a) == hash_token(a)
    assert hash_token(a) != a
