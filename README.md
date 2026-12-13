# PlanteraGo

App Android lên lịch trình du lịch nhóm trong Việt Nam và chia sẻ hành trình (Flutter + FastAPI).

| Thư mục | Nội dung |
|---|---|
| `lib/`, `test/`, `integration_test/` | App Flutter |
| `backend/` | API FastAPI, PostgreSQL (xem `backend/.env.example`) |
| `infra/` | Docker Compose cho máy dev và production, Caddy |
| `web/` | Trang tĩnh: chính sách quyền riêng tư, `assetlinks.json` |
| `docs/` | Thiết kế, kế hoạch, triển khai (`deploy.md`), phát hành Play (`play-release.md`), chạy thử (`e2e-checklist.md`) |

## Chạy trên máy dev

**1. Database** (Docker Desktop phải đang mở; đổi cổng nếu 5432 đã bận):

```powershell
$env:PLANTERAGO_DB_PORT="5433"; docker compose -f infra/docker-compose.yml up -d --wait db
```

**2. Backend** (trong `backend/`, đã có `.env` chép từ `.env.example`, `DATABASE_URL` trỏ đúng cổng):

```powershell
uv sync
uv run alembic upgrade head
uv run uvicorn app.main:app --host 0.0.0.0 --port 8000
```

Mặc định email, ảnh, Google Places và Routes đều dùng bản giả: mã khôi phục mật khẩu được in ra log của backend.

**3. App** (emulator Android gọi backend trên máy qua `10.0.2.2`):

```powershell
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
```

Các `--dart-define` khác: `GOOGLE_WEB_CLIENT_ID` (đăng nhập Google), `PUBLIC_WEB_URL` (trang chính sách quyền riêng tư), `VIETMAP_TILE_KEY` (bản đồ nền VIETMAP; thiếu thì dùng bản đồ demo của MapLibre).

## Kiểm thử

```powershell
Set-Location backend; uv run pytest -q; uv run ruff check .
```

```powershell
flutter analyze; flutter test
```

Chạy thử toàn bộ trên emulator với backend thật: xem `docs/e2e-checklist.md`.

## Phát hành

Xem `docs/deploy.md` (máy chủ) và `docs/play-release.md` (ký app, `flutter build appbundle`, Google Play).
