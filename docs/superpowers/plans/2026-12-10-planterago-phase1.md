# PlanteraGo Phase 1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship the Play-Store-ready core of PlanteraGo: accounts (email/Google, reset, delete), profile + 34-province visited map, trips with invites and roles, hourly itinerary, Google place search, trip map and day routes.

**Architecture:** A new FastAPI + PostgreSQL backend in `backend/` (same layout and conventions as `D:\HotelManageApp\backend-api`) behind Caddy; the existing Flutter app at the repo root talks to it over `/api/v1`. External services (Google token verification, Places, Routes, R2, email) sit behind small Protocol "ports" with fake implementations used in tests and local dev.

**Tech Stack:** Backend: Python 3.12, FastAPI, Pydantic v2 + pydantic-settings, SQLAlchemy 2 async + asyncpg, Alembic, argon2-cffi, PyJWT, google-auth, httpx, boto3, structlog, pytest + pytest-asyncio, ruff, uv. App: Flutter (existing project), flutter_riverpod, dio, go_router, flutter_secure_storage, google_sign_in, google_maps_flutter, image_picker, flutter_image_compress, cached_network_image, app_links, share_plus, intl.

**Spec:** `docs/superpowers/specs/2026-12-10-planterago-phase1-design.md` (read it before any task; section numbers below refer to it).

## Global Constraints

- Everything stays on drive D:. Install uv with `py -3.12 -m pip install --user uv` (user site is a junction into `D:\Dev\tools`); uv cache: set `UV_CACHE_DIR=D:\Dev\cache\uv`.
- Repo has no git yet. "Commit" steps are checkpoints: run them only after the owner agrees to `git init`; otherwise skip and continue.
- Time zone `Asia/Ho_Chi_Minh`; all user-facing text (UI and API error `message`) in Vietnamese.
- API prefix `/api/v1`; error body `{"error": {"code": "<snake_case>", "message": "<tiếng Việt>"}}`.
- Access JWT 15 min (HS256, claim `sub`=user id, `typ`="access"); refresh token opaque 32-byte urlsafe, stored as SHA-256, 30 days, rotated on each use; reuse of a revoked token revokes the whole family.
- Password ≥ 8 chars, hashed with argon2. Email stored lowercase, unique.
- Reset code: 6 digits, 15 min expiry, max 5 wrong attempts, stored hashed; response never reveals whether an email exists.
- Roles `owner|editor|viewer`; editor may only create `viewer` invites; owner-only: change role, remove member, revoke invite, delete trip.
- Trip: name ≤ 80 chars, `end_date >= start_date`, length ≤ 30 days, ≤ 50 members, `province_code` one of the 34.
- Invite: room code 6 chars from `ABCDEFGHJKLMNPQRSTUVWXYZ23456789`, link token 32-byte urlsafe (stored SHA-256), default expiry 7 days, unlimited uses; joining with a higher role upgrades, never downgrades.
- Itinerary kinds `sightseeing|food|transport|stay|other`; `version` int on trips and items; mismatched version → 409 `version_conflict` with the current object in `error.current`.
- Polling: `GET /trips/{id}/changes?since=` every 15 s while a trip screen is open and on app resume.
- Google: `regionCode=VN`, `languageCode=vi`; route default `TWO_WHEELER`, max 25 points, cache 24 h; per user per day 300 place searches/autocompletes and 100 route computations (cache hits not counted), configurable by env.
- Media: presigned PUT valid 10 min; client compresses to long edge ≤ 1600 px, JPEG, < 2 MB.
- Fake providers (`*_PROVIDER=fake`) are refused when `APP_ENV=prod`.
- Flutter: keep existing splash, theme colours (`lib/core/theme/app_colors.dart`), app id `com.planterago.app`, Dart package `planterago`.

## Review Focus

1. **Expired access token mid-session** — the app must refresh once transparently and retry; two parallel 401s must trigger only one refresh; a failed refresh logs the user out to the login screen (Task 13 test `refresh_once_for_parallel_401s`).
2. **Viewer or removed member hitting write endpoints directly** — every trip/itinerary/invite/route endpoint must return 403 (non-member 404) — not just hidden buttons (Task 7/8/9 parametrized permission matrix tests).
3. **Shrinking trip dates with items on removed days** — the PATCH must be rejected with 409 `items_outside_range` listing the count unless `confirm_delete_items=true` (Task 9 test `shrink_dates_requires_confirmation`).
4. **Deep link / room code opened while logged out or already a member** — after login the join preview reappears; an existing member is routed straight to the trip with role upgraded only if higher (Task 8 test `join_existing_member_upgrade_only`, Task 19 test `pending_invite_survives_login`).
5. **Google sign-in with an email that already has a password account** — links to that account (no duplicate user), and a Google-only account can later set a password (Task 3 tests `google_links_existing_email`, `set_password_for_google_only_account`).

---

## API contract (shared by backend and app tasks)

All under `/api/v1`, JSON, `Authorization: Bearer <access>` unless marked public.

| Method & path | Body / query | Returns | Task |
|---|---|---|---|
| GET `/health` (public) | | `{status, version}` | 1 |
| POST `/auth/register` (public) | `{email, password, display_name}` | `TokenPair` 201 | 2 |
| POST `/auth/login` (public) | `{email, password}` | `TokenPair` | 2 |
| POST `/auth/google` (public) | `{id_token}` | `TokenPair` | 3 |
| POST `/auth/refresh` (public) | `{refresh_token}` | `TokenPair` | 2 |
| POST `/auth/logout` | `{refresh_token}` | 204 | 2 |
| POST `/auth/password/forgot` (public) | `{email}` | 202 | 4 |
| POST `/auth/password/reset` (public) | `{email, code, new_password}` | 204 | 4 |
| POST `/auth/password/change` | `{current_password?, new_password}` | 204 | 3 |
| GET/PATCH `/me` | `{display_name?, avatar_key?}` | `Me` | 2 / 6 |
| DELETE `/me` | `{password?}` or `{id_token?}` | 204 | 5 |
| GET `/provinces` (public) | | `[{code,name,slug}]` | 6 |
| GET `/me/visited-provinces` | | `[{province_code, source, trip_id}]` | 6 |
| PUT/DELETE `/me/visited-provinces/{code}` | | 204 | 6 |
| POST `/media/upload-url` | `{purpose: avatar|trip_cover, content_type, size}` | `{upload_url, key, public_url}` | 6 |
| GET/POST `/trips` | `TripCreate` | `[TripSummary]` / `Trip` 201 | 7 |
| GET/PATCH/DELETE `/trips/{id}` | `TripUpdate{..., version, confirm_delete_items?}` | `Trip` | 7 / 9 |
| GET `/trips/{id}/members` | | `[Member]` | 7 |
| PATCH/DELETE `/trips/{id}/members/{user_id}` | `{role}` | `Member` / 204 | 8 |
| POST `/trips/{id}/leave` | | 204 | 8 |
| GET/POST `/trips/{id}/invites` | `{role, expires_in_days?}` | `[Invite]` / `Invite` | 8 |
| DELETE `/trips/{id}/invites/{invite_id}` | | 204 | 8 |
| GET `/invites/preview?code=` or `?token=` | | `InvitePreview` | 8 |
| POST `/invites/join` | `{code?}` or `{token?}` | `{trip_id, role}` | 8 |
| GET/POST `/trips/{id}/items` | `ItemCreate` | `[Item]` / `Item` | 9 |
| PATCH/DELETE `/trips/{id}/items/{item_id}` | `ItemUpdate{..., version}` | `Item` / 204 | 9 |
| GET `/trips/{id}/changes?since=` | ISO datetime | `{server_time, trip?, items[], deleted_item_ids[], members_changed}` | 9 |
| GET `/places/autocomplete?q=&lat=&lng=&session=` | | `[PlaceSuggestion]` | 10 |
| GET `/places/search?q=&type=&lat=&lng=` | | `[Place]` | 10 |
| GET `/places/{google_place_id}` | | `Place` | 10 |
| GET `/places/photo?name=&max=` | | image bytes (proxied) | 10 |
| GET `/trips/{id}/days/{date}/route?mode=` | | `Route` | 11 |

Shapes (field names are binding for the app):
- `TokenPair {access_token, refresh_token, expires_in, user: Me}`
- `Me {id, email, display_name, avatar_url, has_password, has_google}`
- `TripSummary {id, name, province_code, start_date, end_date, cover_url, my_role, member_count, member_avatars: [{display_name, avatar_url}] (≤5, owner first, then editors, viewers, by join time)}`
- `Trip = TripSummary + {destination: Place|null, owner_id, version, updated_at}`
- `Member {user_id, display_name, avatar_url, role, joined_at}`
- `Invite {id, role, room_code, link_url, expires_at, use_count, created_by}` (`link_url` = `{PUBLIC_WEB_URL}/j/{token}`, token returned only on creation)
- `InvitePreview {trip_id, trip_name, owner_name, start_date, end_date, member_count, role, already_member}`
- `Place {id?, google_place_id, name, address, lat, lng, primary_type, rating, rating_count, photo_name}`
- `PlaceSuggestion {google_place_id, main_text, secondary_text}`
- `Item {id, day, start_time "HH:MM", end_time?, kind, title, place: Place|null, note, est_cost_vnd, created_by_name, version, updated_at}`
- `Route {mode, distance_m, duration_s, polyline, legs:[{from_item_id, to_item_id, distance_m, duration_s}]}`
- Inputs: `PlaceIn {google_place_id?, name, address?, lat, lng, primary_type?}` (no `google_place_id` = manual pin); `TripCreate {name, province_code, start_date, end_date, destination: PlaceIn|null, cover_key: str|null}`; `TripUpdate` = any `TripCreate` field + required `version` + optional `confirm_delete_items`; `ItemCreate {day, start_time, end_time?, kind, title, place: PlaceIn|null, note?, est_cost_vnd?}`; `ItemUpdate` = any `ItemCreate` field + required `version`.

---

## File structure

```
backend/
  pyproject.toml, alembic.ini, Dockerfile, .env.example
  app/main.py                     create_app(settings) -> FastAPI
  app/core/config.py              Settings, load_settings()
  app/core/db.py                  engine/session factory, get_session dependency
  app/core/errors.py              AppError(code, message, status, extra) + handlers
  app/core/security.py            hash/verify password, JWT encode/decode, token helpers
  app/core/rate_limit.py          in-process sliding window limiter (per IP / per user)
  app/core/quota.py               daily per-user counters in DB (places/routes)
  app/core/deps.py                current_user, require_trip_role(min_role)
  app/models.py                   Base + all ORM models (one file, like HotelManageApp)
  app/modules/auth/{router,service,schemas,google}.py
  app/modules/auth/email.py       EmailSender port + SmtpSender/ResendSender/FakeSender
  app/modules/users/{router,service,schemas}.py   me, provinces, visited, deletion
  app/modules/media/{router,storage}.py           ObjectStorage port + R2Storage/FakeStorage
  app/modules/trips/{router,service,schemas}.py   trips, members
  app/modules/invites/{router,service,schemas}.py
  app/modules/itinerary/{router,service,schemas}.py  items, changes
  app/modules/places/{router,service,client}.py      PlacesClient port + GooglePlacesClient/FakePlacesClient
  app/modules/routes/{router,service,client}.py      RoutesClient port + GoogleRoutesClient/FakeRoutesClient
  app/data/provinces.json         34 provinces {code,name,slug}
  migrations/versions/0001_initial.py …
  tests/conftest.py, tests/factories.py, tests/fakes.py, tests/integration/test_*.py, tests/unit/test_*.py
infra/docker-compose.yml, infra/docker-compose.prod.yml, infra/caddy/Caddyfile
web/privacy.html, web/delete-account.html, web/join.html, web/.well-known/assetlinks.json
docs/deploy.md, docs/play-release.md, docs/data-sources.md
lib/core/api/{api_client.dart, token_store.dart, api_error.dart}
lib/core/router/app_router.dart
lib/core/widgets/…              shared form fields, async button, empty/error states
lib/features/auth/…             data/auth_repository.dart, providers, login/register/forgot screens
lib/features/profile/…          me_screen, edit_profile, change_password, delete_account
lib/features/provinces/…        provinces.dart (34 static), province_map.dart (painter), visited providers
lib/features/trips/…            trips_list, trip_form, trip_detail shell, trip models/repository
lib/features/itinerary/…        day timeline, item_form, changes poller
lib/features/members/…          members tab, invite sheet, join screen, deep link handler
lib/features/places/…           place search sheet, places repository
lib/features/map/…              trip map screen, route overlay
assets/geo/vn_provinces_34.json simplified GeoJSON
```

---

### Task 1: Backend scaffold, config, DB, errors, test harness

**Files:**
- Create: `backend/pyproject.toml`, `backend/alembic.ini`, `backend/migrations/env.py`, `backend/migrations/versions/0001_initial.py` (empty schema + `citext` extension), `backend/app/main.py`, `backend/app/core/{config,db,errors}.py`, `backend/app/models.py` (Base only), `backend/tests/conftest.py`, `backend/tests/integration/test_health.py`, `infra/docker-compose.yml`, `backend/.env.example`, `backend/Dockerfile`

**Interfaces:**
- Produces: `create_app(settings: Settings | None = None) -> FastAPI`; `Settings` fields: `app_env: Literal["dev","test","prod"]`, `app_version`, `database_url`, `jwt_secret`, `public_web_url`, `google_client_ids: list[str]`, `email_provider: Literal["fake","smtp","resend"]`, `storage_provider: Literal["fake","r2"]`, `places_provider` / `routes_provider: Literal["fake","google"]`, `google_server_key`, `r2_*`, `smtp_*`, `resend_api_key`, `mail_from`, `quota_places_per_day=300`, `quota_routes_per_day=100`; `class AppError(Exception)(code: str, message: str, status: int = 400, extra: dict | None = None)`; `get_session() -> AsyncIterator[AsyncSession]`. Test fixtures: `client: httpx.AsyncClient`, `session: AsyncSession`, `make_settings(**overrides)`, `app_with(settings)`.

- [ ] **Step 1:** Install uv (`py -3.12 -m pip install --user uv`), start Docker Desktop, write `infra/docker-compose.yml` with `db: postgres:16-alpine` (user/password `planterago`/`planterago_dev_only`, port 5432, init script creating DB `planterago_test`). Run `docker compose -f infra/docker-compose.yml up -d db`. Expected: `pg_isready` healthy.
- [ ] **Step 2: Write failing tests** `tests/integration/test_health.py`:
  - `test_health_returns_version`: GET `/api/v1/health` → 200, `{"status":"ok","version":"test-sha"}`.
  - `test_app_error_shape`: a test-only route raising `AppError("x_code","Lỗi thử",418)` → 418, body `{"error":{"code":"x_code","message":"Lỗi thử"}}`.
  - `test_validation_error_shape`: POST bad JSON to a test route with a Pydantic body → 422, `error.code == "validation_error"`, message in Vietnamese.
  - `test_prod_refuses_fake_providers`: `make_settings(app_env="prod", email_provider="fake")` raises `ValueError`.
- [ ] **Step 3:** Run `cd backend; uv run pytest -q` → FAIL (module not found).
- [ ] **Step 4:** Implement the files above. Conftest mirrors HotelManageApp: session-scoped `alembic upgrade head` on `TEST_DATABASE_URL` (default `postgresql+asyncpg://planterago:planterago_dev_only@localhost:5432/planterago_test`), truncate all tables except `provinces` after each test.
- [ ] **Step 5:** `uv run pytest -q` and `uv run ruff check .` → all pass, no lint errors.
- [ ] **Step 6: Commit** `feat(backend): scaffold FastAPI app, config, db and test harness`.

### Task 2: Email/password accounts, JWT, refresh rotation, /me

**Files:**
- Create: `app/core/security.py`, `app/core/deps.py`, `app/core/rate_limit.py`, `app/modules/auth/{router,service,schemas}.py`, `migrations/versions/0002_users_tokens.py`, `tests/factories.py`, `tests/integration/test_auth_email.py`, `tests/unit/test_security.py`
- Modify: `app/models.py` (User, RefreshToken), `app/main.py` (include router)

**Interfaces:**
- Consumes: Task 1 `AppError`, `get_session`, `Settings.jwt_secret`.
- Produces: `hash_password(p: str) -> str`, `verify_password(p: str, h: str) -> bool`, `create_access_token(user_id: UUID, settings) -> str`, `issue_token_pair(session, user, device_label: str | None) -> TokenPair`, `rotate_refresh(session, raw: str) -> TokenPair`, `revoke_all_refresh(session, user_id)`; dependency `current_user() -> User` (401 `unauthorized` / `token_expired`); `RateLimiter(key_fn, limit: int, window_s: int)` used as dependency; factory `make_user(session, email=..., password=..., google_sub=None) -> User`.

- [ ] **Step 1: Write failing tests** (`test_auth_email.py`):
  - `test_register_returns_tokens_and_me`: 201, `user.email == "an@example.com"` (input `" An@Example.com "`), `has_password is True`.
  - `test_register_duplicate_email_409`: code `email_taken`.
  - `test_register_short_password_422`: password `"1234567"` → `validation_error`.
  - `test_login_wrong_password_401`: code `invalid_credentials` (same code for unknown email).
  - `test_refresh_rotates`: refresh returns a new refresh token; old one → 401 `invalid_refresh`.
  - `test_refresh_reuse_revokes_family`: after reuse of old token, the newest token also → 401.
  - `test_expired_access_401_token_expired`: token made with `exp` in the past → `token_expired`.
  - `test_logout_revokes_refresh`.
  - `test_login_rate_limited`: 11th login in 60 s from same IP → 429 `rate_limited`.
- [ ] **Step 2:** `uv run pytest tests/integration/test_auth_email.py -q` → FAIL.
- [ ] **Step 3:** Implement. `User(id UUID pk, email CITEXT unique, password_hash str|None, google_sub str|None unique, display_name str(60), avatar_key str|None, created_at, updated_at)`; `RefreshToken(id, user_id fk cascade, family_id UUID, token_hash unique, device_label, expires_at, revoked_at, replaced_by_id)`. Login limiter 10/min/IP; register 5/min/IP.
- [ ] **Step 4:** Tests pass; ruff clean.
- [ ] **Step 5: Commit** `feat(auth): email accounts with rotating refresh tokens`.

### Task 3: Google sign-in and change/set password

**Files:**
- Create: `app/modules/auth/google.py`, `tests/fakes.py` (FakeGoogleVerifier), `tests/integration/test_auth_google.py`, `tests/integration/test_password_change.py`

**Interfaces:**
- Consumes: Task 2 `issue_token_pair`, `revoke_all_refresh`.
- Produces: `class GoogleVerifier(Protocol): async def verify(self, id_token: str) -> GoogleIdentity` where `GoogleIdentity(sub: str, email: str, email_verified: bool, name: str | None, picture: str | None)`; `GoogleAuthVerifier(client_ids)` uses `google.oauth2.id_token.verify_oauth2_token` in a thread; dependency `get_google_verifier()` overridable in tests.

- [ ] **Step 1: Write failing tests:**
  - `test_google_creates_user`: new sub → user with `has_password False`, `has_google True`, display_name from `name`.
  - `test_google_links_existing_email`: existing password user `an@example.com`, Google identity same email verified → same user id, now `has_google True`; user count stays 1.
  - `test_google_unverified_email_rejected`: `email_verified False` → 401 `google_email_unverified`.
  - `test_google_invalid_token_401`: verifier raises → `invalid_google_token`.
  - `test_change_password_requires_current`: wrong current → 400 `wrong_password`; right → 204, other refresh tokens revoked, new password logs in.
  - `test_set_password_for_google_only_account`: no `current_password` needed when `password_hash` is null → 204, then email login works.
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement. **Step 4:** Run → PASS.
- [ ] **Step 5: Commit** `feat(auth): Google sign-in with account linking, change/set password`.

### Task 4: Forgot / reset password by emailed code

**Files:**
- Create: `app/modules/auth/email.py`, `migrations/versions/0003_password_reset.py`, `tests/integration/test_password_reset.py`
- Modify: `app/models.py` (PasswordResetCode), `tests/fakes.py` (FakeEmailSender records `sent: list[EmailMessage]`)

**Interfaces:**
- Produces: `class EmailSender(Protocol): async def send(self, to: str, subject: str, text: str, html: str | None = None) -> None`; `SmtpSender`, `ResendSender` (httpx POST `https://api.resend.com/emails`), `FakeSender`; `get_email_sender()` dependency chosen by `settings.email_provider`.

- [ ] **Step 1: Write failing tests:**
  - `test_forgot_unknown_email_still_202_and_sends_nothing`.
  - `test_forgot_sends_6_digit_code`: one email to the user, subject `"Mã khôi phục mật khẩu PlanteraGo"`, body contains a 6-digit code.
  - `test_reset_with_code_sets_password_and_revokes_tokens`.
  - `test_reset_wrong_code_5_attempts_then_locked`: 5 wrong → `invalid_code`, 6th even with right code → `code_locked`.
  - `test_reset_expired_code`: code older than 15 min → `invalid_code`.
  - `test_new_code_invalidates_previous`.
  - `test_forgot_rate_limited`: >3 requests per email per 15 min → 429 (still no info leak in message).
- [ ] **Step 2–4:** Run FAIL → implement (code via `secrets.randbelow(10**6)` zero-padded, stored as SHA-256 of `code+user_id`) → PASS.
- [ ] **Step 5: Commit** `feat(auth): forgot/reset password via email code`.

### Task 5: Account deletion with ownership transfer

**Files:**
- Create: `app/modules/users/service.py` (`delete_account`), `tests/integration/test_account_deletion.py`
- Modify: `app/modules/users/router.py` (DELETE `/me`)

**Interfaces:**
- Consumes: Task 3 `GoogleVerifier`; Task 6 `ObjectStorage.delete(key)`; Task 7 models `Trip`, `TripMember`; Task 9 `ItineraryItem.created_by`. **Run this task after Task 9** (it is numbered here to keep account work together).
- Produces: `async def delete_account(session, user: User, storage: ObjectStorage) -> None`.

- [ ] **Step 1: Write failing tests:**
  - `test_delete_requires_reauth`: password user without/with wrong `password` → 400 `reauth_required`/`wrong_password`; Google-only user must send `id_token` whose `sub` matches.
  - `test_delete_transfers_owner_to_earliest_editor`: trip with viewer (joined 1st) and editor (joined 2nd) → editor becomes owner.
  - `test_delete_transfers_to_earliest_member_when_no_editor`.
  - `test_delete_solo_trip_deleted`.
  - `test_items_keep_with_deleted_creator`: item survives, API shows `created_by_name == "Người dùng đã xoá"`.
  - `test_delete_removes_tokens_visited_and_avatar`: FakeStorage records avatar key deleted; login afterwards → `invalid_credentials`.
- [ ] **Step 2–4:** FAIL → implement in one transaction → PASS.
- [ ] **Step 5: Commit** `feat(users): account deletion with trip ownership transfer`.

### Task 6: Provinces, profile, visited provinces, media upload URLs

**Files:**
- Create: `app/data/provinces.json`, `migrations/versions/0004_provinces_visited.py` (table + seed from JSON), `app/modules/users/{router,schemas}.py`, `app/modules/media/{router,storage}.py`, `tests/integration/test_profile.py`, `tests/integration/test_media.py`, `docs/data-sources.md`

**Interfaces:**
- Produces: `class ObjectStorage(Protocol): def presign_put(self, key: str, content_type: str, max_bytes: int, expires_s: int = 600) -> str; def public_url(self, key: str) -> str; async def delete(self, key: str) -> None`; `R2Storage` (boto3 s3 client with `endpoint_url=https://<account>.r2.cloudflarestorage.com`); `FakeStorage`. Helper `media_url(key: str | None) -> str | None`. Provinces JSON = the 34 post-merger units (codes per Decision on administrative codes 2025; source recorded in `docs/data-sources.md`).

- [ ] **Step 1: Write failing tests:**
  - `test_provinces_list_has_34`: includes `{"name": "Thành phố Hà Nội"}` and `{"name": "Thành phố Hồ Chí Minh"}`.
  - `test_patch_me_display_name`: trims, 1–60 chars else 422.
  - `test_patch_me_avatar_key_must_belong_to_user`: key not under `avatars/{user_id}/` → 400 `invalid_media_key`.
  - `test_visited_put_delete_idempotent`: PUT twice → one row, `source "manual"`; unknown code → 404 `province_not_found`.
  - `test_upload_url_validates`: `content_type` not in `image/jpeg|image/png|image/webp` → 400; size > 2_000_000 → 400 `file_too_large`; ok → key `avatars/{user_id}/{uuid}.jpg` or `covers/{user_id}/{uuid}.jpg`. Trip `cover_key` (Task 7) must likewise start with `covers/{caller_id}/` → else 400 `invalid_media_key`.
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Commit** `feat(users): provinces, profile, visited provinces, media upload URLs`.

### Task 7: Trips, members, role guard, optimistic versioning

**Files:**
- Create: `migrations/versions/0005_trips.py`, `app/modules/trips/{router,service,schemas}.py`, `tests/integration/test_trips.py`, `tests/integration/test_trip_permissions.py`
- Modify: `app/models.py` (Place, Trip, TripMember), `app/core/deps.py`

**Interfaces:**
- Consumes: Task 6 `media_url`, provinces table.
- Produces: `require_trip_role(min_role: Literal["viewer","editor","owner"])` dependency returning `TripAccess(trip: Trip, member: TripMember)` — 404 `trip_not_found` for non-members/deleted, 403 `forbidden` for insufficient role; `ROLE_RANK = {"viewer":0,"editor":1,"owner":2}`; `async def upsert_place(session, place: PlaceIn) -> Place` (by `google_place_id`, or new row for manual pins); `bump_version(obj, expected: int)` raising 409 `version_conflict` with `extra={"current": <serialized>}`.

- [ ] **Step 1: Write failing tests:**
  - `test_create_trip_owner_member`: creator is `owner`, `version 1`, `member_count 1`, cover null → `cover_url null`.
  - `test_trip_validation`: name 81 chars, end before start, 31 days (`start 2027-01-01`, `end 2027-01-31` is 31 days → reject; `2027-01-30` ok), unknown province → 422/404 with codes `validation_error`/`province_not_found`.
  - `test_list_trips_only_mine_sorted`: upcoming by `start_date` asc then past by `end_date` desc.
  - `test_patch_trip_version_conflict`: PATCH with `version 1` twice → second 409, `error.current.version == 2`.
  - `test_trip_permissions` parametrized over `(role, method, path, expected)` covering GET/PATCH/DELETE trip and GET members for `owner|editor|viewer|stranger` (stranger 404, viewer PATCH 403, editor DELETE 403, owner DELETE 204 → soft delete, then 404 for all).
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Commit** `feat(trips): trips, membership roles and optimistic versioning`.

### Task 8: Invites (room code + link), join, member management, leave

**Files:**
- Create: `migrations/versions/0006_invites.py`, `app/modules/invites/{router,service,schemas}.py`, `tests/integration/test_invites.py`, `tests/integration/test_members.py`

**Interfaces:**
- Consumes: Task 7 `require_trip_role`, `ROLE_RANK`.
- Produces: `generate_room_code() -> str` (unique retry ×5), invite endpoints per contract; `Invite.link_url` built from `settings.public_web_url`; `async def preview_by_token(session, token: str, user: User | None) -> InvitePreview` and `preview_by_code(...)` (raise 404 `invite_invalid`; `already_member False` when `user` is None) — Task 12 uses `preview_by_token` without a user.

- [ ] **Step 1: Write failing tests:**
  - `test_owner_creates_editor_invite`: `room_code` matches `^[A-HJ-NP-Z2-9]{6}$`, `expires_at` ≈ now+7d, `link_url` starts with `https://planterago.test/j/`.
  - `test_editor_can_only_invite_viewer`: editor role=editor → 403; role=viewer → 201. Viewer → 403.
  - `test_preview_by_code_and_token`: returns trip name, `already_member False`; expired/revoked → 404 `invite_invalid`.
  - `test_join_adds_member`; `test_join_existing_member_upgrade_only`: viewer joining editor invite → editor; editor joining viewer invite → stays editor.
  - `test_join_full_trip_409`: 50 members → `trip_full`.
  - `test_owner_changes_role_and_removes`; `test_cannot_change_own_owner_role_or_remove_owner` → 400 `owner_immutable`.
  - `test_leave`: viewer leaves → 204; owner leaves → 400 `owner_must_transfer`.
  - `test_owner_revokes_invite`: then join → 404 `invite_invalid`.
  - `test_room_code_lookup_case_insensitive_and_trimmed` (" abc234 " finds `ABC234`).
- [ ] **Step 2–4:** FAIL → implement → PASS. Owner transfer endpoint is out of scope; owner "transfers" by PATCHing another member to `owner` (that member becomes owner, previous owner becomes editor) — add test `test_owner_transfer_via_role_patch`.
- [ ] **Step 5: Commit** `feat(invites): room codes, invite links, join and member management`.

### Task 9: Itinerary items, changes feed, date shrink rule, auto visited provinces

**Files:**
- Create: `migrations/versions/0007_itinerary.py`, `app/modules/itinerary/{router,service,schemas}.py`, `tests/integration/test_itinerary.py`, `tests/integration/test_changes.py`, `tests/integration/test_visited_auto.py`
- Modify: `app/modules/trips/service.py` (shrink rule), `app/modules/users/service.py` (auto visited)

**Interfaces:**
- Consumes: Task 7 `require_trip_role`, `upsert_place`, `bump_version`.
- Produces: `ItineraryItem` model per spec §7 (+ `updated_at` indexed); `async def sync_visited_from_trips(session, user_id) -> None` called at the start of `GET /me/visited-provinces` (adds `source="trip"` rows for ended trips unless a `visited_province_dismissals(user_id, trip_id)` row exists; DELETE of a `trip`-sourced province inserts that dismissal).

- [ ] **Step 1: Write failing tests:**
  - `test_create_item_validation`: `day` outside trip range → 422 `day_out_of_range`; `end_time < start_time` → 422; title 1–120 chars; `est_cost_vnd >= 0`.
  - `test_items_sorted_by_day_then_start_time`.
  - `test_item_with_place_upserts_once`: two items with same `google_place_id` → one `places` row.
  - `test_viewer_cannot_write_items` (POST/PATCH/DELETE → 403), stranger → 404.
  - `test_item_version_conflict_returns_current`.
  - `test_changes_since_returns_updates_and_deletions`: after edit+delete, `changes?since=t0` includes the edited item and `deleted_item_ids`; `since=server_time` from that response → empty lists; `members_changed True` after someone joins.
  - `test_shrink_dates_requires_confirmation`: items on 2027-01-03, shrink end to 01-02 → 409 `items_outside_range` with `extra.count == 1`; with `confirm_delete_items=true` → 200 and item soft-deleted.
  - `test_visited_auto_after_trip_end`: trip ended yesterday → province appears with `source "trip"`; after DELETE it does not come back on next GET.
- [ ] **Step 2–4:** FAIL → implement → PASS (also re-run Task 5 tests now that items exist).
- [ ] **Step 5: Commit** `feat(itinerary): hourly items, changes feed, date-shrink guard, auto visited`.

### Task 10: Places proxy with field masks, cache, quota, photo proxy

**Files:**
- Create: `app/modules/places/{router,service,client}.py`, `app/core/quota.py`, `migrations/versions/0008_quota_cache.py` (`usage_counters(user_id, day, kind, count)`, `route_cache`), `tests/integration/test_places.py`, `tests/unit/test_google_places_client.py`

**Interfaces:**
- Produces: `class PlacesClient(Protocol): async def autocomplete(q, lat, lng, session_token) -> list[PlaceSuggestion]; async def text_search(q, included_type, lat, lng) -> list[Place]; async def details(place_id) -> Place; async def photo(name, max_px) -> tuple[bytes, str]`; `GooglePlacesClient(api_key, http: httpx.AsyncClient)` calling `https://places.googleapis.com/v1/places:autocomplete`, `places:searchText`, `places/{id}`, `{photoName}/media` with `X-Goog-FieldMask` = `places.id,places.displayName,places.formattedAddress,places.location,places.primaryType,places.rating,places.userRatingCount,places.photos` (details without `places.` prefix), `regionCode="VN"`, `languageCode="vi"`, `includedRegionCodes=["vn"]`, `locationBias.circle` radius 30 km when lat/lng given; `async def consume_quota(session, user_id, kind: Literal["places","routes"], limit: int) -> None` raising 429 `daily_quota_exceeded` with message `"Hôm nay bạn đã tìm quá nhiều, thử lại ngày mai"`.

- [ ] **Step 1: Write failing tests:**
  - Unit (httpx `MockTransport`): `test_text_search_sends_field_mask_and_region` asserts headers `X-Goog-Api-Key`, `X-Goog-FieldMask`, JSON `regionCode=="VN"`, `languageCode=="vi"`; maps response to `Place` (rating, rating_count, `photo_name` = first photo name).
  - Integration with `FakePlacesClient`: `test_search_sorted_by_rating_then_count` (spec "nổi bật"); `test_quota_301st_search_429` (set `quota_places_per_day=3` in settings for the test → 4th call 429); `test_photo_proxy_does_not_leak_key` (response body = fake bytes, no `key=` anywhere in headers); `test_places_requires_auth` → 401.
- [ ] **Step 2–4:** FAIL → implement (day boundary in `Asia/Ho_Chi_Minh`) → PASS.
- [ ] **Step 5: Commit** `feat(places): Google Places proxy with quota and photo proxy`.

### Task 11: Day routes via Routes API with cache

**Files:**
- Create: `app/modules/routes/{router,service,client}.py`, `tests/integration/test_routes.py`, `tests/unit/test_google_routes_client.py`

**Interfaces:**
- Consumes: Task 9 items, Task 10 `consume_quota`, `route_cache` table, Task 7 `require_trip_role("viewer")`.
- Produces: `class RoutesClient(Protocol): async def compute(points: list[tuple[float,float]], mode: Literal["TWO_WHEELER","DRIVE","WALK"]) -> Route` (legs without item ids); `GoogleRoutesClient` POST `https://routes.googleapis.com/directions/v2:computeRoutes`, FieldMask `routes.distanceMeters,routes.duration,routes.polyline.encodedPolyline,routes.legs.distanceMeters,routes.legs.duration`, `languageCode="vi"`, `regionCode="VN"`, `routingPreference` only for DRIVE/TWO_WHEELER (`TRAFFIC_UNAWARE`).

- [ ] **Step 1: Write failing tests:**
  - `test_route_uses_items_in_time_order_with_coordinates`: 3 items (one without place) → client called with 2 points in start_time order; legs mapped to item ids.
  - `test_route_fewer_than_2_points_returns_empty`: `distance_m 0`, `legs []`, client not called, quota not consumed.
  - `test_route_cache_hit_skips_client_and_quota`: second identical call → client call count stays 1.
  - `test_route_cache_invalidated_by_item_change`.
  - `test_route_more_than_25_points_400` → `too_many_points`.
  - `test_route_default_mode_two_wheeler`.
  - Unit: `test_duration_string_parsed` (`"1234s"` → 1234).
- [ ] **Step 2–4:** FAIL → implement (cache key = SHA-256 of mode + rounded 6-dp coords) → PASS.
- [ ] **Step 5: Commit** `feat(routes): day route computation with cache`.

### Task 12: Production infra, web pages, deploy and Play docs

**Files:**
- Create: `infra/docker-compose.prod.yml`, `infra/caddy/Caddyfile`, `web/privacy.html`, `web/delete-account.html`, `web/join.html`, `web/.well-known/assetlinks.json` (template with `SHA256_FINGERPRINT` placeholder), `docs/deploy.md`, `docs/play-release.md`
- Modify: `backend/app/main.py` (GET `/j/{token}` → serve `join.html` with trip name + room code server-side rendered via preview service; 404 page for invalid)

**Interfaces:**
- Consumes: Task 8 preview service `async def preview_by_token(session, token) -> InvitePreview`.

- [ ] **Step 1: Write failing tests** `tests/integration/test_web_pages.py`: `test_join_page_shows_trip_and_code` (HTML contains trip name, room code, link `https://play.google.com/store/apps/details?id=com.planterago.app`); `test_join_page_invalid_token_404_friendly` (Vietnamese text "Lời mời không còn hiệu lực"); `test_join_page_escapes_html` (trip name `<script>` is escaped).
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5:** Write the infra/docs. Caddy: `api.{$API_DOMAIN}` → backend:8000; `{$WEB_DOMAIN}` → static `web/` plus `/j/*` → backend. Compose: `migrate` one-off + `backend` + `caddy`, secrets from `--env-file`, managed Postgres via `DATABASE_URL` (optional `db` under profile `local-db`), as in HotelManageApp. `delete-account.html`: login form (email/password or Google button via Google Identity Services) calling `/api/v1/auth/*` then `DELETE /api/v1/me`. `privacy.html` covers spec §8. `docs/deploy.md`: env table for every Settings field, Google Cloud key restrictions (Android key: package `com.planterago.app` + SHA-1; server key: Places API (New) + Routes API only, IP-restricted to VPS), budget alerts, R2 bucket + public domain, email provider. `docs/play-release.md`: upload keystore creation (`keytool`, kept outside repo), `key.properties`, `flutter build appbundle`, Data safety answers, content rating, closed testing 12 testers/14 days checklist, assetlinks fingerprint from Play App Signing.
- [ ] **Step 6:** `docker compose -f infra/docker-compose.prod.yml --env-file infra/example.prod.env config` → valid config (no missing-variable errors with the example file).
- [ ] **Step 7: Commit** `chore(infra): production compose, Caddy, web pages, deploy and Play docs`.

### Task 13: Flutter core — API client, token store, router shell, auth state

**Files:**
- Modify: `pubspec.yaml` (add dependencies from Tech Stack + dev `mocktail`), `lib/main.dart` (ProviderScope, `MaterialApp.router`), `lib/features/splash/splash_screen.dart` (on finish: go to `/trips` if logged in, else `/login`)
- Create: `lib/core/config.dart` (`apiBaseUrl` from `--dart-define=API_BASE_URL`, default `http://10.0.2.2:8000/api/v1`), `lib/core/api/{api_client,token_store,api_error}.dart`, `lib/core/router/app_router.dart`, `lib/features/auth/data/{auth_repository,models}.dart`, `lib/features/auth/auth_controller.dart`, `test/core/api_client_test.dart`

**Interfaces:**
- Produces: `class ApiError implements Exception {final String code; final String message; final int status; final Map<String,dynamic>? extra;}`; `final apiClientProvider = Provider<Dio>`; `class TokenStore {Future<void> save(TokenPair); Future<String?> access(); Future<String?> refresh(); Future<void> clear();}`; `final authControllerProvider = AsyncNotifierProvider<AuthController, Me?>` with `login(email,pw)`, `register(email,pw,name)`, `loginWithGoogle()`, `logout()`, `refreshMe()`; routes: `/splash`, `/login`, `/register`, `/forgot`, `/trips` (tab 1), `/me` (tab 2) inside a `StatefulShellRoute` with bottom `NavigationBar` labels "Chuyến đi" / "Tôi"; `/trips/new`, `/trips/:id` (tabs Lịch trình/Bản đồ/Thành viên), `/trips/:id/edit`, `/join?code=|token=`. Redirect: unauthenticated → `/login?from=<location>`.

- [ ] **Step 1: Write failing tests** (`api_client_test.dart`, Dio with a fake `HttpClientAdapter`):
  - `refresh_once_for_parallel_401s`: two requests get 401 `token_expired`; exactly one `/auth/refresh` call; both requests retried with the new token and succeed.
  - `failed_refresh_clears_tokens_and_emits_logout`.
  - `error_body_maps_to_ApiError` (code/message/extra from `{"error":{...}}`; network failure → `ApiError(code:"network", message:"Không có kết nối mạng")`).
- [ ] **Step 2:** `flutter test test/core` → FAIL. **Step 3:** Implement (QueuedInterceptor). **Step 4:** PASS; `flutter analyze` no new errors.
- [ ] **Step 5: Commit** `feat(app): API client with token refresh, router shell and auth state`.

### Task 14: Auth screens (login, register, forgot/reset, Google)

**Files:**
- Create: `lib/features/auth/screens/{login_screen,register_screen,forgot_password_screen}.dart`, `lib/core/widgets/{app_text_field,primary_button}.dart`, `test/features/auth/auth_screens_test.dart`
- Modify: `android/app/build.gradle.kts` only if google_sign_in needs it (no google-services plugin; use `serverClientId` from `--dart-define=GOOGLE_WEB_CLIENT_ID`)

**Interfaces:**
- Consumes: Task 13 `authControllerProvider`, `ApiError`.

- [ ] **Step 1: Write failing widget tests** (repository overridden with a fake):
  - `login_validates_email_and_password` ("Email không hợp lệ", "Mật khẩu tối thiểu 8 ký tự").
  - `login_shows_server_error_message` (`invalid_credentials` → shows `ApiError.message`).
  - `register_success_navigates_to_trips`.
  - `forgot_flow_two_steps`: email step → code+new password step → success snackbar "Đã đổi mật khẩu, hãy đăng nhập" and back to login.
  - `google_button_calls_loginWithGoogle`.
  - `login_returns_to_from_location` (`/login?from=/join?code=ABC234` → after login goes to `/join?code=ABC234`).
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Commit** `feat(app): login, register, forgot password and Google sign-in screens`.

### Task 15: "Tôi" tab — profile, avatar, password, logout, delete account

**Files:**
- Create: `lib/features/profile/{me_screen,edit_profile_screen,change_password_screen,delete_account_screen}.dart`, `lib/features/profile/profile_repository.dart`, `lib/core/media/upload_image.dart`, `test/features/profile/profile_test.dart`

**Interfaces:**
- Consumes: Task 13; backend `/me`, `/media/upload-url`, `/auth/password/change`, `DELETE /me`.
- Produces: `Future<String> uploadImage(XFile file, {required String purpose})` (compress to long edge 1600, JPEG quality 85, PUT to presigned URL, returns key) — reused by Task 17.

- [ ] **Step 1: Write failing widget tests:**
  - `change_password_hides_current_field_for_google_only` (`has_password false` → only new-password fields, title "Đặt mật khẩu").
  - `delete_account_requires_typing_confirmation` (button disabled until password entered / Google re-auth done; confirm dialog text mentions trips ownership transfer).
  - `logout_clears_and_goes_to_login`.
  - `privacy_link_opens_public_url` (`{PUBLIC_WEB_URL}/privacy`).
- [ ] **Step 2–4:** FAIL → implement (Me screen also hosts the province map card from Task 16 via a placeholder slot) → PASS.
- [ ] **Step 5: Commit** `feat(app): profile, avatar, password management and account deletion`.

### Task 16: 34-province visited map

**Files:**
- Create: `assets/geo/vn_provinces_34.json` (simplified GeoJSON, properties `code`, `name`; ≤ 400 KB), `lib/features/provinces/{provinces.dart,province_map.dart,visited_controller.dart,visited_map_screen.dart}`, `test/features/provinces/province_map_test.dart`, update `docs/data-sources.md` (source + licence)
- Modify: `pubspec.yaml` assets, Task 15 Me screen card ("Đã đến x/34" + mini map → full screen)

**Interfaces:**
- Produces: `const kProvinces = <Province>[...34]` (same codes as backend JSON); `class ProvinceMap extends StatelessWidget {ProvinceMap({required Set<String> visited, ValueChanged<String>? onTap});}` using `CustomPainter` with pre-projected paths and hit testing via `Path.contains`.

- [ ] **Step 1: Write failing tests:**
  - `geojson_has_34_codes_matching_kProvinces`.
  - `tap_inside_hanoi_reports_its_code` (tap at Hà Nội centroid in widget coordinates → onTap called with Hà Nội code).
  - `counter_shows_visited_count` ("Đã đến 2/34").
  - `toggle_calls_put_then_delete` (controller with fake repo; optimistic update reverted on error with snackbar).
- [ ] **Step 2–4:** FAIL → implement → PASS. Islands (Hoàng Sa, Trường Sa) drawn as part of their provinces' geometry per source data.
- [ ] **Step 5: Commit** `feat(app): offline 34-province visited map`.

### Task 17: Trips list and create/edit trip

**Files:**
- Create: `lib/features/trips/{models.dart,trips_repository.dart,trips_list_screen.dart,trip_form_screen.dart,trip_card.dart,province_picker.dart}`, `test/features/trips/trips_test.dart`
- Modify: delete `lib/features/home/home_placeholder.dart` and its test references

**Interfaces:**
- Consumes: Task 15 `uploadImage`; Task 20 `showPlaceSearchSheet` (until Task 20 lands, destination field shows only province picker — Task 20 adds the "Địa điểm cụ thể" field).
- Produces: `Trip`, `TripSummary`, `Member`, `Place` Dart models (fromJson matching API contract); `final tripsProvider`, `final tripProvider = FutureProvider.family<Trip, String>`; `TripsRepository` methods mirroring the endpoints.

- [ ] **Step 1: Write failing tests:**
  - `list_splits_upcoming_and_past` (section headers "Sắp tới / Đang diễn ra" and "Đã qua" relative to today in Asia/Ho_Chi_Minh).
  - `empty_state_offers_create_and_join` ("Tạo chuyến đi", "Nhập mã phòng").
  - `form_rejects_end_before_start_and_over_30_days`.
  - `card_shows_role_badge_and_default_gradient_cover_when_null`.
  - `edit_conflict_409_shows_reload_dialog` ("Có người vừa sửa chuyến đi này").
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Commit** `feat(app): trips list and trip create/edit`.

### Task 18: Trip detail — day timeline, item editor, polling

**Files:**
- Create: `lib/features/itinerary/{models.dart,itinerary_repository.dart,trip_detail_screen.dart,day_timeline.dart,item_tile.dart,item_form_sheet.dart,changes_poller.dart}`, `test/features/itinerary/itinerary_test.dart`

**Interfaces:**
- Consumes: Task 17 models/providers; Task 20 `showPlaceSearchSheet` (place field) and `RouteSummary` leg durations (shown between tiles once Task 20/route exists; render nothing if absent).
- Produces: `final itemsProvider = NotifierProvider.family<ItemsNotifier, List<Item>, String>` applying `changes` payloads; `class ChangesPoller` (15 s `Timer.periodic` while screen visible + on `AppLifecycleState.resumed`, stops on dispose; 403/404 → pops to `/trips` with snackbar "Bạn không còn ở trong chuyến đi này").

- [ ] **Step 1: Write failing tests** (fake clock + fake repo):
  - `tabs_one_per_trip_day_with_vietnamese_labels` ("Ngày 1 · T6 01/01").
  - `viewer_sees_no_add_or_edit_controls`.
  - `items_sorted_and_overlap_warning_icon`.
  - `poller_applies_updates_and_deletions_every_15s`.
  - `poller_kicked_out_on_403`.
  - `item_save_409_shows_latest_and_keeps_user_input` (dialog "Có người vừa sửa mục này", form reloaded with server values, user's unsaved text shown for copy).
  - `offline_shows_cached_trip_read_only`: last successful trip+items are cached as JSON (via `shared_preferences`, key `trip_cache_{id}`, last 5 trips); when the fetch fails with `ApiError.code == "network"` the cached data renders with banner "Đang xem bản lưu tạm – không có mạng" and all edit controls disabled.
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Commit** `feat(app): hourly itinerary timeline with live polling`.

### Task 19: Members, invites, join by code/link, deep links

**Files:**
- Create: `lib/features/members/{members_tab.dart,invite_sheet.dart,join_screen.dart,deep_link_listener.dart,members_repository.dart}`, `test/features/members/members_test.dart`
- Modify: `android/app/src/main/AndroidManifest.xml` (intent-filter `android:autoVerify="true"` for `https://${WEB_DOMAIN}/j/*`, host via manifest placeholder from `--dart-define`/gradle property `webDomain`), `android/app/build.gradle.kts` (`manifestPlaceholders["webDomain"]`)

**Interfaces:**
- Consumes: Task 13 router (`/join`), backend invite endpoints.
- Produces: `class PendingInvite` kept in a provider (survives login redirect).

- [ ] **Step 1: Write failing tests:**
  - `owner_sees_role_menu_editor_sees_viewer_only_invite`.
  - `invite_sheet_shows_code_and_share_text` (share text: "Tham gia chuyến đi \"{name}\" trên PlanteraGo: {link_url} (mã phòng {code})").
  - `join_preview_then_join_navigates_to_trip`.
  - `pending_invite_survives_login` (deep link while logged out → login → join preview shown).
  - `already_member_opens_trip_directly`.
  - `code_input_uppercases_and_strips_spaces`.
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Commit** `feat(app): members, invites and join via code or link`.

### Task 20: Place search, trip map and day route

**Files:**
- Create: `lib/features/places/{places_repository.dart,place_search_sheet.dart}`, `lib/features/map/{trip_map_tab.dart,markers.dart,route_overlay.dart,route_repository.dart}`, `test/features/places/place_search_test.dart`, `test/features/map/route_test.dart`
- Modify: `android/app/src/main/AndroidManifest.xml` (`com.google.android.geo.API_KEY` = `${mapsApiKey}` placeholder from gradle property `MAPS_API_KEY` read from `android/local.properties`, never committed), Task 17 form (destination place field), Task 18 item form (place field, leg durations)

**Interfaces:**
- Produces: `Future<Place?> showPlaceSearchSheet(BuildContext, {LatLng? near, String? initialType})` (autocomplete with 300 ms debounce + session token; chips "Tham quan / Quán ăn / Cà phê / Lưu trú" mapping to `tourist_attraction|restaurant|cafe|lodging`; results show rating ★ and count; option "Ghim trên bản đồ" returns a manual Place); `class RouteSummary {int distanceM; int durationS; List<Leg> legs; String polyline;}`; `String formatDistance(int m)` ("850 m", "12,4 km"), `String formatDuration(int s)` ("38 phút", "1 giờ 5 phút").

- [ ] **Step 1: Write failing tests:**
  - `search_debounces_and_uses_session_token` (typing 5 chars fast → 1 autocomplete call).
  - `quota_error_shows_message` (`daily_quota_exceeded` message shown inline).
  - `format_distance_and_duration_vietnamese` (850→"850 m", 12400→"12,4 km", 2280→"38 phút", 3900→"1 giờ 5 phút").
  - `route_polyline_decodes` (known encoded polyline → expected first/last LatLng).
  - `markers_numbered_in_day_order_and_coloured_by_kind` (pure function `buildMarkerSpecs(items)` → labels "1","2"; kinds → colours).
  - `mode_switch_refetches_route` (TWO_WHEELER default label "Xe máy", switch to "Ô tô").
  - `location_permission_only_requested_on_my_location_tap` (fake permission service: opening the map tab requests nothing; tapping "Vị trí của tôi" requests once; denied → snackbar "Bạn chưa cho phép truy cập vị trí"). Map uses `myLocationEnabled` only after grant; permission via `geolocator`'s `requestPermission` (add `geolocator` to deps, `ACCESS_COARSE_LOCATION` + `ACCESS_FINE_LOCATION` in manifest).
- [ ] **Step 2–4:** FAIL → implement (map tab: day filter chips "Tất cả / Ngày N", tap marker → item sheet, long-press for editors → item form prefilled with manual pin; summary card "12,4 km · 38 phút") → PASS.
- [ ] **Step 5: Commit** `feat(app): place search, trip map and day routes`.

### Task 21: Release build and end-to-end run

**Files:**
- Modify: `android/app/build.gradle.kts` (release `signingConfig` from `android/key.properties` if present, else debug — file and keystore ignored by `.gitignore`), `.gitignore` (`android/key.properties`, `*.jks`, `android/local.properties`, `backend/.env`), `README.md` (run backend, run app with dart-defines)
- Create: `.claude/launch.json` entry not needed; add `docs/e2e-checklist.md`

- [ ] **Step 1:** Backend: `cd backend; uv run pytest -q; uv run ruff check .` → all green. App: `flutter analyze` (no errors), `flutter test` → all pass.
- [ ] **Step 2:** Run backend locally with fakes except Places/Routes if a server key is provided (`docker compose -f infra/docker-compose.yml up -d`, `uv run alembic upgrade head`, `uv run uvicorn app.main:app --port 8000`). Run app on the emulator with `--dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1`.
- [ ] **Step 3:** Walk `docs/e2e-checklist.md` with two accounts: register A → create trip → invite (code) → register B joins as viewer → B sees no edit controls → A promotes B to editor → B adds an item; A sees it within 15 s → A shrinks dates (confirmation shown) → forgot password for A (code from FakeSender log) → delete B's account → A's trip unaffected. Screenshot each step.
- [ ] **Step 4:** `flutter build appbundle --release --dart-define=...` succeeds (debug signing if no keystore yet) and `aapt2 dump badging` shows `com.planterago.app`.
- [ ] **Step 5: Commit** `chore(release): release signing config, e2e checklist`.
