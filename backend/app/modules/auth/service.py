"""Accounts and tokens: register, login, refresh rotation with reuse detection, logout."""

import hashlib
import hmac
import secrets
import uuid
from datetime import UTC, datetime, timedelta

from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.errors import AppError
from app.core.security import (
    create_access_token,
    hash_password,
    hash_token,
    new_refresh_token,
    verify_password,
)
from app.models import PasswordResetCode, RefreshToken, User
from app.modules.auth.google import GoogleIdentity, GoogleVerifier, InvalidGoogleToken
from app.modules.auth.schemas import TokenPair
from app.modules.media.storage import ObjectStorage, media_url
from app.modules.users.schemas import to_me

# Verified against when the email is unknown, so response time does not reveal registered emails.
_DUMMY_HASH = hash_password("not-a-real-password")


def _invalid_credentials() -> AppError:
    return AppError("invalid_credentials", "Email hoặc mật khẩu không đúng", 401)


INVALID_REFRESH_MESSAGE = "Phiên đăng nhập không còn hiệu lực, vui lòng đăng nhập lại"


def _invalid_refresh() -> AppError:
    return AppError("invalid_refresh", INVALID_REFRESH_MESSAGE, 401)


async def issue_token_pair(
    session: AsyncSession,
    user: User,
    settings: Settings,
    *,
    family_id: uuid.UUID | None = None,
    device_label: str | None = None,
    storage: ObjectStorage | None = None,
) -> tuple[TokenPair, RefreshToken]:
    """Create a refresh token row (not committed) and the matching token pair."""
    now = datetime.now(UTC)
    raw = new_refresh_token()
    family_id = family_id or uuid.uuid4()
    row = RefreshToken(
        id=uuid.uuid4(),
        user_id=user.id,
        family_id=family_id,
        token_hash=hash_token(raw),
        device_label=device_label,
        expires_at=now + timedelta(days=settings.refresh_token_days),
        created_at=now,
    )
    session.add(row)
    lifetime = timedelta(minutes=settings.access_token_minutes)
    access = create_access_token(
        user.id, settings.jwt_secret.get_secret_value(), lifetime, session_id=family_id
    )
    pair = TokenPair(
        access_token=access,
        refresh_token=raw,
        expires_in=int(lifetime.total_seconds()),
        user=to_me(user, media_url(storage, user.avatar_key) if storage else None),
    )
    return pair, row


async def register(
    session: AsyncSession, settings: Settings, *, email: str, password: str, display_name: str
) -> TokenPair:
    exists = await session.scalar(select(User.id).where(User.email == email))
    if exists is not None:
        raise AppError("email_taken", "Email này đã được đăng ký", 409)
    user = User(email=email, password_hash=hash_password(password), display_name=display_name)
    session.add(user)
    await session.flush()
    pair, _ = await issue_token_pair(session, user, settings)
    await session.commit()
    return pair


async def login(
    session: AsyncSession,
    settings: Settings,
    *,
    email: str,
    password: str,
    storage: ObjectStorage | None = None,
) -> TokenPair:
    user = await session.scalar(select(User).where(User.email == email))
    if user is None or user.password_hash is None:
        verify_password(password, _DUMMY_HASH)
        raise _invalid_credentials()
    if not verify_password(password, user.password_hash):
        raise _invalid_credentials()
    pair, _ = await issue_token_pair(session, user, settings, storage=storage)
    await session.commit()
    return pair


async def google_sign_in(
    session: AsyncSession,
    settings: Settings,
    verifier: GoogleVerifier,
    id_token: str,
    storage: ObjectStorage | None = None,
) -> TokenPair:
    """Sign in with a Google ID token: find by Google sub, else link by verified email,
    else create a password-less account."""
    try:
        identity = await verifier.verify(id_token)
    except InvalidGoogleToken as exc:
        raise AppError(
            "invalid_google_token", "Không xác thực được tài khoản Google, vui lòng thử lại", 401
        ) from exc
    if not identity.email_verified:
        raise AppError(
            "google_email_unverified", "Email của tài khoản Google này chưa được xác minh", 401
        )
    email = identity.email.strip().lower()

    user = await session.scalar(select(User).where(User.google_sub == identity.sub))
    if user is None:
        user = await session.scalar(select(User).where(User.email == email).with_for_update())
        if user is not None:
            if user.google_sub is not None:
                raise AppError(
                    "google_account_conflict",
                    "Email này đã liên kết với một tài khoản Google khác",
                    409,
                )
            user.google_sub = identity.sub
        else:
            user = User(
                email=email,
                password_hash=None,
                google_sub=identity.sub,
                display_name=_display_name(identity),
            )
            session.add(user)
        await session.flush()
    pair, _ = await issue_token_pair(session, user, settings, storage=storage)
    await session.commit()
    return pair


def _display_name(identity: GoogleIdentity) -> str:
    name = (identity.name or "").strip() or identity.email.split("@", 1)[0]
    return name[:60]


async def change_password(
    session: AsyncSession,
    user: User,
    *,
    current_password: str | None,
    new_password: str,
    keep_session_id: uuid.UUID | None,
) -> None:
    """Change the password (or set a first one for a Google-only account) and sign out every
    other device. `keep_session_id` is the caller's refresh-token family, which stays valid."""
    if user.password_hash is not None and (
        current_password is None or not verify_password(current_password, user.password_hash)
    ):
        raise AppError("wrong_password", "Mật khẩu hiện tại không đúng", 400)
    user.password_hash = hash_password(new_password)
    conditions = [RefreshToken.user_id == user.id, RefreshToken.revoked_at.is_(None)]
    if keep_session_id is not None:
        conditions.append(RefreshToken.family_id != keep_session_id)
    await session.execute(
        update(RefreshToken).where(*conditions).values(revoked_at=datetime.now(UTC))
    )
    await session.commit()


RESET_CODE_MINUTES = 15
RESET_CODE_MAX_ATTEMPTS = 5


def _reset_code_hash(code: str, user_id: uuid.UUID) -> str:
    return hashlib.sha256(f"{code}{user_id}".encode()).hexdigest()


def _invalid_code() -> AppError:
    return AppError("invalid_code", "Mã khôi phục không đúng hoặc đã hết hạn", 400)


async def request_password_reset(session: AsyncSession, email: str) -> str | None:
    """Create a fresh 6-digit code for the account and return it, or None if there is no such
    account. Any earlier unused code stops working."""
    user = await session.scalar(select(User).where(User.email == email))
    if user is None:
        return None
    now = datetime.now(UTC)
    await session.execute(
        update(PasswordResetCode)
        .where(PasswordResetCode.user_id == user.id, PasswordResetCode.used_at.is_(None))
        .values(used_at=now)
    )
    code = f"{secrets.randbelow(10**6):06d}"
    session.add(
        PasswordResetCode(
            user_id=user.id,
            code_hash=_reset_code_hash(code, user.id),
            expires_at=now + timedelta(minutes=RESET_CODE_MINUTES),
            attempts=0,
            created_at=now,
        )
    )
    await session.commit()
    return code


async def reset_password(
    session: AsyncSession, *, email: str, code: str, new_password: str
) -> None:
    """Set a new password with an emailed code and sign out every device."""
    user = await session.scalar(select(User).where(User.email == email))
    if user is None:
        raise _invalid_code()
    now = datetime.now(UTC)
    row = await session.scalar(
        select(PasswordResetCode)
        .where(PasswordResetCode.user_id == user.id, PasswordResetCode.used_at.is_(None))
        .order_by(PasswordResetCode.created_at.desc())
        .limit(1)
        .with_for_update()
    )
    if row is None or row.expires_at <= now:
        raise _invalid_code()
    if row.attempts >= RESET_CODE_MAX_ATTEMPTS:
        raise AppError("code_locked", "Bạn đã nhập sai quá nhiều lần, vui lòng yêu cầu mã mới", 400)
    if not hmac.compare_digest(row.code_hash, _reset_code_hash(code, user.id)):
        row.attempts += 1
        await session.commit()
        raise _invalid_code()
    row.used_at = now
    user.password_hash = hash_password(new_password)
    await revoke_all_refresh(session, user.id)
    await session.commit()


async def rotate_refresh(
    session: AsyncSession, settings: Settings, raw: str, storage: ObjectStorage | None = None
) -> TokenPair:
    now = datetime.now(UTC)
    row = await session.scalar(
        select(RefreshToken).where(RefreshToken.token_hash == hash_token(raw)).with_for_update()
    )
    if row is None:
        raise _invalid_refresh()
    if row.revoked_at is not None:
        if not await _is_lost_response_retry(session, row, now):
            # Reuse of a rotated/revoked token: assume theft, kill the whole family.
            await _revoke_family(session, row.family_id, now)
            await session.commit()
            raise _invalid_refresh()
        # The app never received the token this one was rotated into: drop that one and
        # issue a fresh pair below, so the device keeps exactly one live token.
        await _revoke_family(session, row.family_id, now)
    if row.expires_at <= now:
        raise _invalid_refresh()
    user = await session.get(User, row.user_id)
    if user is None:
        raise _invalid_refresh()
    pair, new_row = await issue_token_pair(
        session,
        user,
        settings,
        family_id=row.family_id,
        device_label=row.device_label,
        storage=storage,
    )
    if row.revoked_at is None:
        row.revoked_at = now
    row.replaced_by_id = new_row.id
    await session.commit()
    return pair


REFRESH_RETRY_GRACE = timedelta(seconds=60)


async def _is_lost_response_retry(session: AsyncSession, row: RefreshToken, now: datetime) -> bool:
    """True when `row` was rotated moments ago and its replacement was never used: the app
    most likely lost the answer on a weak network and is retrying with the token it still has.
    A token revoked any other way (logout, password change) or long ago never qualifies."""
    if row.replaced_by_id is None or row.revoked_at is None:
        return False
    if now - row.revoked_at > REFRESH_RETRY_GRACE:
        return False
    replacement = await session.get(RefreshToken, row.replaced_by_id, with_for_update=True)
    return replacement is not None and replacement.revoked_at is None


async def logout(session: AsyncSession, user: User, raw: str) -> None:
    await session.execute(
        update(RefreshToken)
        .where(
            RefreshToken.token_hash == hash_token(raw),
            RefreshToken.user_id == user.id,
            RefreshToken.revoked_at.is_(None),
        )
        .values(revoked_at=datetime.now(UTC))
    )
    await session.commit()


async def revoke_all_refresh(session: AsyncSession, user_id: uuid.UUID) -> None:
    """Revoke every live refresh token of a user (caller commits)."""
    await session.execute(
        update(RefreshToken)
        .where(RefreshToken.user_id == user_id, RefreshToken.revoked_at.is_(None))
        .values(revoked_at=datetime.now(UTC))
    )


async def _revoke_family(session: AsyncSession, family_id: uuid.UUID, now: datetime) -> None:
    await session.execute(
        update(RefreshToken)
        .where(RefreshToken.family_id == family_id, RefreshToken.revoked_at.is_(None))
        .values(revoked_at=now)
    )
