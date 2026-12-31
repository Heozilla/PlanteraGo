# Triển khai lên Vercel + Neon (miễn phí)

Thay cho VPS + Docker ([deploy.md](deploy.md)) khi không có máy chủ riêng. Hai project Vercel
dùng chung repo này, cùng vùng Singapore với database:

| Thành phần | Ở đâu | Domain |
|---|---|---|
| Backend FastAPI | Vercel project `planterago-api`, Root Directory `backend` | `api.plantera.io.vn` |
| Trang web tĩnh | Vercel project `planterago-web`, Root Directory `web` | `plantera.io.vn` |
| PostgreSQL | Neon, region AWS Singapore (`ap-southeast-1`) | — |
| Ảnh | Cloudflare R2 (không đổi) | `media.plantera.io.vn` |

`backend/index.py` là entrypoint, `backend/vercel.json` đặt function ở `sin1`.
`web/vercel.json` chuyển `/j/*`, `/delete-account`, `/api/*` sang backend, giống Caddyfile.

## 1. Neon

1. neon.tech → tạo project `planterago`, Postgres 16, region **AWS Asia Pacific (Singapore)**.
2. **Connect** → bỏ chọn *Connection pooling* (dùng kết nối trực tiếp, backend tự giữ pool) →
   copy connection string. Backend tự đổi `postgresql://…?sslmode=require&channel_binding=require`
   sang dạng asyncpg, nên dán nguyên chuỗi Neon đưa.

## 2. Migration

GitHub → repo → **Settings → Secrets and variables → Actions → New repository secret**:
`DATABASE_URL` = chuỗi ở trên. Rồi **Actions → Migrate database → Run workflow**.
Workflow cũng tự chạy khi `main` có migration mới.

## 3. Project `planterago-api`

vercel.com → **Add New → Project** → import `Heozilla/PlanteraGo` → **Root Directory** `backend`,
Framework **FastAPI** (hoặc *Other*). Environment Variables (Production):

| Biến | Giá trị |
|---|---|
| `APP_ENV` | `prod` |
| `APP_VERSION` | ví dụ `1.0.0` |
| `TRUST_PROXY_HEADERS` | `true` |
| `DATABASE_URL` | chuỗi Neon |
| `JWT_SECRET` | 64 ký tự ngẫu nhiên |
| `PUBLIC_WEB_URL` | `https://plantera.io.vn` |
| `GOOGLE_CLIENT_IDS` | `["<android-upload>","<android-debug>",…,"<web>"]` |
| `GOOGLE_WEB_CLIENT_ID` | Client ID Web |
| `PLACES_PROVIDER`, `ROUTES_PROVIDER` | `vietmap` |
| `VIETMAP_API_KEY` | khoá dịch vụ VIETMAP |
| `EMAIL_PROVIDER` | `resend` |
| `MAIL_FROM` | `PlanteraGo <no-reply@plantera.io.vn>` |
| `RESEND_API_KEY` | khoá Resend |
| `STORAGE_PROVIDER` | `r2` |
| `R2_ACCOUNT_ID`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY` | từ Cloudflare |
| `R2_BUCKET` | `planterago-media` |
| `R2_PUBLIC_BASE_URL` | `https://media.plantera.io.vn` |

Deploy, rồi **Settings → Domains → Add** `api.plantera.io.vn`.

## 4. Project `planterago-web`

Import lại cùng repo → **Root Directory** `web`, Framework *Other*, không biến môi trường →
Deploy → **Domains → Add** `plantera.io.vn`.

## 5. DNS (Cloudflare)

Vercel hiện bản ghi cần tạo cho mỗi domain (thường `A @ 76.76.21.21` và
`CNAME api cname.vercel-dns.com`, hoặc giá trị riêng của project). Tạo đúng như Vercel ghi,
**Proxy status = DNS only** (đám mây xám) để Vercel tự cấp HTTPS.

## 6. Kiểm tra

```powershell
curl.exe https://api.plantera.io.vn/api/v1/health
curl.exe -I https://plantera.io.vn/privacy
curl.exe -I https://plantera.io.vn/terms
```

Health phải trả `{"status":"ok",…}`. Lỗi cấu hình nằm ở Vercel → Deployments → Logs
(backend báo đúng tên biến thiếu).

## Giới hạn cần biết

- Gói Hobby: function chạy tối đa 300 s mỗi request, body tối đa 4,5 MB (ảnh tải thẳng lên R2
  bằng presigned URL nên không bị ảnh hưởng), chỉ một region, chỉ dùng phi thương mại.
- Neon free: 0,5 GB dữ liệu, tự ngủ sau 5 phút rảnh (lần truy vấn đầu chậm thêm khoảng 1 s).
- Cache tìm địa điểm nằm trong RAM của từng instance, nên trúng cache ít hơn trên VPS.
