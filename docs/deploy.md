# Triển khai backend PlanteraGo lên máy chủ

> Không có VPS? Xem [deploy-vercel.md](deploy-vercel.md) (Vercel + Neon, miễn phí).

Tài liệu này dành cho chủ dự án. Kết quả cuối cùng:

- `https://<WEB_DOMAIN>`: trang giới thiệu, `/terms`, `/privacy`, `/delete-account`, link mời `/j/<token>`, `/.well-known/assetlinks.json`.
- `https://<API_DOMAIN>/api/v1`: API cho app Android.

Mọi thứ chạy bằng Docker Compose trên một VPS. Caddy tự lấy chứng chỉ HTTPS từ Let's Encrypt. Migration database tự chạy trước khi backend khởi động.

## 1. Chuẩn bị

| Việc | Ghi chú |
|---|---|
| VPS Linux (Ubuntu 24.04), 2 vCPU / 4 GB RAM | Mở cổng 22, 80, 443. Cài Docker Engine và Compose plugin theo hướng dẫn chính thức của Docker. |
| Tên miền | Ví dụ `planterago.vn` cho web và `api.planterago.vn` cho API. |
| PostgreSQL 16 managed | Neon, Supabase, hoặc nhà cung cấp khác. Bật sao lưu tự động. Hoặc chạy Postgres ngay trên VPS (mục 4). |
| Google Cloud có bật thanh toán | Mục 5. |
| Cloudflare R2 | Mục 6. |
| Dịch vụ gửi email | Resend hoặc SMTP, mục 7. |

**DNS:** tạo bản ghi `A` (và `AAAA` nếu VPS có IPv6) cho `WEB_DOMAIN` và `API_DOMAIN`, trỏ về IP của VPS. Đợi DNS cập nhật xong rồi mới chạy Caddy, nếu không Let's Encrypt sẽ cấp chứng chỉ thất bại.

## 2. Cấu hình

Trên VPS:

```bash
git clone https://github.com/Heozilla/PlanteraGo.git
cd PlanteraGo
cp infra/example.prod.env infra/prod.env
nano infra/prod.env        # điền giá trị thật, đổi PLANTERAGO_ENV_FILE=prod.env
chmod 600 infra/prod.env
```

`infra/prod.env` chứa mật khẩu và khoá bí mật: **không bao giờ commit file này** (đã có trong `.gitignore`).

### Biến cho Docker Compose

| Biến | Bắt buộc | Ý nghĩa |
|---|---|---|
| `PLANTERAGO_ENV_FILE` | Có | Tên file env này, tính từ thư mục `infra/`, ví dụ `prod.env`. Container đọc lại chính file này. |
| `WEB_DOMAIN` | Có | Tên miền trang web, ví dụ `planterago.vn`. |
| `API_DOMAIN` | Có | Tên miền API, ví dụ `api.planterago.vn`. |
| `ACME_EMAIL` | Có | Email nhận thông báo từ Let's Encrypt. |
| `APP_VERSION` | Không | Nhãn phiên bản, hiện trong `/api/v1/health`. Mặc định `latest`. |
| `BACKEND_WORKERS` | Không | Số tiến trình uvicorn. Mặc định 2 (đủ cho VPS 2 vCPU). |
| `LOCAL_DB_PASSWORD` | Chỉ với `local-db` | Mật khẩu Postgres chạy trên VPS. |

### Biến cho backend

| Biến | Bắt buộc | Mặc định | Ý nghĩa |
|---|---|---|---|
| `APP_ENV` | Có | | Compose đặt sẵn `prod`. Ở `prod` backend từ chối mọi provider `fake`. |
| `DATABASE_URL` | Có | | `postgresql+asyncpg://USER:PASSWORD@HOST:5432/DB`. Nhà cung cấp bắt SSL thì thêm `?ssl=require`. |
| `JWT_SECRET` | Có | | Ít nhất 32 ký tự ngẫu nhiên: `python3 -c "import secrets; print(secrets.token_urlsafe(48))"`. Đổi khoá này sẽ đăng xuất mọi người. |
| `APP_VERSION` | Không | `dev` | Compose đặt từ biến cùng tên. |
| `LOG_LEVEL` | Không | `INFO` | `DEBUG`, `INFO`, `WARNING`, `ERROR`. |
| `TIMEZONE` | Không | `Asia/Ho_Chi_Minh` | Dùng để tính "hôm nay" (chuyến đã kết thúc, hạn mức theo ngày). |
| `ACCESS_TOKEN_MINUTES` | Không | `15` | Thời hạn access token (1–60). |
| `REFRESH_TOKEN_DAYS` | Không | `30` | Thời hạn refresh token (1–90). |
| `PUBLIC_WEB_URL` | Có | | `https://<WEB_DOMAIN>`, dùng để tạo link mời `…/j/<token>`. |
| `GOOGLE_CLIENT_IDS` | Có (để đăng nhập Google) | `[]` | Danh sách JSON mọi OAuth client ID được phép: Android và Web. |
| `GOOGLE_WEB_CLIENT_ID` | Không | | Web client ID cho nút Google trên `/delete-account`. Phải có trong `GOOGLE_CLIENT_IDS`. |
| `PLACES_PROVIDER` | Có | `fake` | `vietmap` ở production (mục 5b). `google` chỉ dùng được với tài khoản thanh toán ngoài Việt Nam. |
| `ROUTES_PROVIDER` | Có | `fake` | `vietmap` ở production. |
| `VIETMAP_API_KEY` | Khi dùng VIETMAP | | Khoá **dịch vụ** VIETMAP cho tìm địa điểm và chỉ đường (mục 5b). Chỉ đặt trên server. |
| `GOOGLE_SERVER_KEY` | Khi `*_PROVIDER=google` | | Khoá server cho Places API (New) và Routes API. Không dùng ở Việt Nam. |
| `QUOTA_PLACES_PER_DAY` | Không | `300` | Lượt tìm/gợi ý/chi tiết địa điểm mỗi người mỗi ngày (không tính lượt lấy từ cache). |
| `QUOTA_ROUTES_PER_DAY` | Không | `100` | Lượt tính tuyến đường mỗi người mỗi ngày (không tính lượt lấy từ cache). |
| `EMAIL_PROVIDER` | Có | `fake` | `resend` hoặc `smtp`. |
| `MAIL_FROM` | Có | | Ví dụ `PlanteraGo <no-reply@planterago.vn>`; tên miền phải đã xác minh với dịch vụ email. |
| `RESEND_API_KEY` | Khi `resend` | | |
| `SMTP_HOST`, `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD` | Khi `smtp` | cổng `587` | STARTTLS trên cổng 587. |
| `STORAGE_PROVIDER` | Có | `fake` | `r2`. |
| `R2_ACCOUNT_ID`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `R2_BUCKET`, `R2_PUBLIC_BASE_URL` | Khi `r2` | | Mục 6. |

Backend kiểm tra cấu hình lúc khởi động và báo rõ biến nào thiếu hoặc sai.

## 3. Chạy lần đầu và cập nhật

```bash
docker compose -f infra/docker-compose.prod.yml --env-file infra/prod.env up -d --build
docker compose -f infra/docker-compose.prod.yml --env-file infra/prod.env ps
curl https://<API_DOMAIN>/api/v1/health      # {"status":"ok","version":"..."}
```

Thứ tự khởi động: `migrate` chạy `alembic upgrade head` rồi thoát → `backend` → `caddy` (khi backend đã khoẻ).

**Cập nhật phiên bản mới:**

```bash
git pull
# sửa APP_VERSION trong infra/prod.env
docker compose -f infra/docker-compose.prod.yml --env-file infra/prod.env up -d --build
```

**Xem log:** `docker compose -f infra/docker-compose.prod.yml --env-file infra/prod.env logs -f backend`

**Kiểm tra cấu hình trước khi chạy:** `docker compose -f infra/docker-compose.prod.yml --env-file infra/prod.env config --quiet`

## 4. PostgreSQL ngay trên VPS (không bắt buộc)

Nếu chưa dùng Postgres managed:

```bash
# trong prod.env:
#   LOCAL_DB_PASSWORD=<mật khẩu mạnh>
#   DATABASE_URL=postgresql+asyncpg://planterago:<mật khẩu đó>@db:5432/planterago
docker compose -f infra/docker-compose.prod.yml --env-file infra/prod.env --profile local-db up -d --build
```

Khi đó **bạn tự lo sao lưu**, ví dụ cron hằng ngày:

```bash
docker compose -f infra/docker-compose.prod.yml --env-file infra/prod.env exec -T db \
  pg_dump -U planterago planterago | gzip > /backup/planterago-$(date +%F).sql.gz
```

Giữ bản sao lưu tối đa 30 ngày (chính sách quyền riêng tư đã ghi như vậy) và chép ra ngoài VPS.

## 5. Google Cloud (chỉ đăng nhập Google)

> **Google Maps Platform không dùng được ở Việt Nam:** Google không cho tài khoản thanh toán đặt ở Việt Nam dùng Maps, Places, Routes (Việt Nam nằm trong danh sách *prohibited territories* của Maps Platform). Vì vậy bản đồ, tìm địa điểm và chỉ đường dùng **VIETMAP** (mục 5b). Google Cloud chỉ còn dùng cho **đăng nhập Google**, và phần này không cần bật thanh toán.

1. Tạo project.
2. **Google Auth Platform** (màn hình đồng ý OAuth): loại *External*, tên app, email hỗ trợ, authorized domain `<WEB_DOMAIN>`, link `/privacy`; bấm **Publish app** để chuyển sang *In production*. Với các scope mặc định (`email`, `profile`, `openid`), Google không bắt xác minh app.
3. **Clients**:
   - Loại **Web application**: Authorized JavaScript origins `https://<WEB_DOMAIN>`. Client ID này là `GOOGLE_WEB_CLIENT_ID`, và app Android dùng nó làm `serverClientId` để lấy ID token.
   - Loại **Android**: package `com.planterago.app` + SHA-1. Tạo một client cho mỗi SHA-1: upload key, khoá debug của từng máy dev, và **khoá ký ứng dụng của Play** (Play Console → Kiểm tra tính toàn vẹn của ứng dụng → Ký ứng dụng).
   - Đưa tất cả client ID vào `GOOGLE_CLIENT_IDS`.

## 5b. VIETMAP (bản đồ, tìm địa điểm, chỉ đường)

Đăng ký ở **maps.vietmap.vn** (Console). Gói miễn phí: 60.000 transaction, không cần thẻ. Cách tính: mỗi lần tìm/gợi ý/chi tiết địa điểm = 1; mỗi lần chỉ đường = 1 × (⌊số điểm / 5⌋ + 1); 25 ô bản đồ = 1.

1. Tạo **khoá dịch vụ** (service key) cho Autocomplete v4, Place v4, Route v4 → `VIETMAP_API_KEY` trong `infra/prod.env`. Khoá này **chỉ để trên server**.
2. Tạo **khoá tilemap** (bản đồ nền) → dùng khi build app: `--dart-define=VIETMAP_TILE_KEY=...`. Khoá này nằm trong app nên ai cũng đọc được; trong Console đặt giới hạn lượt dùng cho nó.
3. Đặt `PLACES_PROVIDER=vietmap`, `ROUTES_PROVIDER=vietmap`.
4. Theo dõi số transaction trong Console. Backend đã giới hạn mỗi người dùng 300 lượt tìm và 100 lượt chỉ đường mỗi ngày (`QUOTA_*`), và lưu kết quả tìm kiếm 15 phút, tuyến đường 24 giờ.

Khác với Google: VIETMAP **không có điểm đánh giá ★ và ảnh địa điểm**, nên kết quả tìm giữ thứ tự liên quan của VIETMAP (kèm khoảng cách); không có chế độ đi bộ, nên "Đi bộ" tính theo quãng đường xe máy với tốc độ đi bộ.

## 6. Cloudflare R2

1. Tạo bucket, ví dụ `planterago-media` → `R2_BUCKET`.
2. Bucket → Settings → **Custom domain**: gắn ví dụ `media.planterago.vn` → `R2_PUBLIC_BASE_URL=https://media.planterago.vn`. Ảnh được đọc công khai qua tên file ngẫu nhiên.
3. R2 → Manage API tokens: tạo token quyền **Object Read & Write**, chỉ cho bucket này → `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`. `R2_ACCOUNT_ID` là Account ID trên trang tổng quan R2.
4. App tải ảnh lên thẳng R2 bằng URL có chữ ký do backend cấp (sống 10 phút, tối đa 2 MB). App Android không cần cấu hình CORS.

## 7. Email

- **Resend:** thêm tên miền gửi, tạo các bản ghi DNS (SPF, DKIM) Resend đưa ra, đợi xác minh, tạo API key → `RESEND_API_KEY`, `EMAIL_PROVIDER=resend`.
- **SMTP:** dùng thông tin SMTP của nhà cung cấp, `EMAIL_PROVIDER=smtp`. Nên có SPF/DKIM để thư không vào spam.

Thử: trong app chọn "Quên mật khẩu" với email của bạn, mã 6 số phải tới trong 1 phút.

## 8. Trang web và Android App Links

- Trước khi phát hành, sửa `web/privacy.html`: điền **ngày hiệu lực**, **email liên hệ**, **tên nhà cung cấp email** và **nhà cung cấp máy chủ/database** (các chỗ trong ngoặc vuông `[...]`).
- `web/.well-known/assetlinks.json`: thay `SHA256_FINGERPRINT` bằng chứng chỉ SHA-256 của **khoá ký ứng dụng của Play** (Play Console → Kiểm tra tính toàn vẹn của ứng dụng → Ký ứng dụng). Có thể thêm SHA-256 của upload key vào cùng danh sách để thử bản tự ký. Kiểm tra: `https://<WEB_DOMAIN>/.well-known/assetlinks.json` trả JSON, rồi dùng công cụ Statement List Tester của Google.
- Trang `/j/<token>` hiện tên chuyến đi, mã phòng và nút tải app. Khi app đã cài và App Links đã xác minh, Android mở thẳng app.
- Trang `/delete-account` là URL xoá tài khoản khai báo trên Play Console.

## 9. Kiểm tra sau khi triển khai

- [ ] `https://<API_DOMAIN>/api/v1/health` trả `status: ok`.
- [ ] `https://<WEB_DOMAIN>/privacy` hiển thị đúng, không còn chỗ `[...]`.
- [ ] `https://<WEB_DOMAIN>/terms` hiển thị đúng phiên bản điều khoản và địa chỉ nhận báo cáo, mở được khi chưa đăng nhập.
- [ ] `https://<WEB_DOMAIN>/delete-account` hiện form; nút Google hiện nếu đã đặt `GOOGLE_WEB_CLIENT_ID`.
- [ ] Tạo chuyến đi và lời mời trong app, mở link `/j/...` trên trình duyệt: thấy tên chuyến đi và mã phòng.
- [ ] Quên mật khẩu: email tới nơi.
- [ ] Tải ảnh đại diện: ảnh hiện từ `R2_PUBLIC_BASE_URL`.
- [ ] Tìm địa điểm và xem tuyến đường trong app chạy được (khoá server đúng IP và đúng API).
