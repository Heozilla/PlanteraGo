# Bàn giao PlanteraGo (cập nhật 18/12/2026)

Tài liệu này giúp một phiên AI mới (Antigravity hoặc Claude) nắm toàn bộ dự án mà không cần đọc lại lịch sử chat. **Không có khoá bí mật nào trong file này**: khoá nằm trong `android/key.properties`, `backend/.env` và biến môi trường của Vercel/GitHub, và chủ dự án giữ riêng.

## 1. Dự án là gì, hạn chót

- App Android **lên lịch trình du lịch theo nhóm** trong Việt Nam (đồ án môn học). Flutter + FastAPI.
- **Hạn chót: 13/01/2027 app phải lên CH Play chính thức.**
- Chủ dự án nói tiếng Việt; mọi giao tiếp với họ và mọi chữ trong app bằng **tiếng Việt**. Hướng dẫn họ thao tác thì làm từng bước nhỏ, chờ họ gửi ảnh chụp màn hình.

## 2. Trạng thái Google Play

| Mốc | Ngày |
|---|---|
| Tài khoản nhà phát triển **TTKStudio** (cá nhân), app `com.planterago.app` | 12/12/2026 |
| Thử nghiệm nội bộ, bản 2 (1.0.1) | 14/12 |
| Đủ 12/12 mục thiết lập ứng dụng (chính sách, An toàn dữ liệu, phân loại nội dung, trang cửa hàng…) | 14/12 |
| **Thử nghiệm khép kín (Alpha)** được duyệt, đã có **≥ 12 người thử tham gia** | 15/12 |
| Bản mới nhất đã build: **1.0.9 (versionCode 10)**, `build/app/outputs/bundle/release/app-release.aab` | 18/12 |
| **Đủ 14 ngày thử nghiệm** → nút "Đăng ký phát hành công khai" sáng | **~29/12** |
| Google duyệt đơn phát hành chính thức (có thể tới 7 ngày) | đầu tháng 1 |

- Tài khoản cho người duyệt của Google: `vantien732031+review@gmail.com` (mật khẩu chủ dự án giữ), có chuyến mẫu **"Đà Lạt 3 ngày cùng nhóm"** và 3 món đồ mang. **Không đổi mật khẩu, không xoá dữ liệu này** cho tới khi app lên chính thức.
- Khai báo An toàn dữ liệu cần có: Tên, Email, Mã nhận dạng người dùng, Ảnh (ảnh đại diện, bìa, **nhật ký**), Lịch sử tìm kiếm (xử lý tạm thời), Nội dung khác do người dùng tạo (lịch trình, đồ mang, **nhật ký**), **Thông tin tài chính → Lịch sử mua hàng** (quỹ và khoản chi tiêu; chủ dự án cần xác nhận đã khai); không chia sẻ với bên thứ ba; không có vị trí (app chỉ xin **vị trí gần đúng** và chỉ dùng trên máy). **Thêm chức năng thu thập loại dữ liệu mới thì phải cập nhật khai báo này và `web/privacy.html` trước khi phát hành.**
- Phân loại nội dung: "Mọi loại ứng dụng khác", người dùng tương tác (chỉ bạn bè được mời), có nội dung trực tuyến (bản đồ VIETMAP), không mua hàng, không chia sẻ vị trí. Đối tượng: 18+.

## 3. Hạ tầng production

| Thành phần | Ở đâu |
|---|---|
| Backend FastAPI | Vercel project `planterago-api` (thư mục `backend`, entry `backend/index.py`, vùng `sin1`), tên miền `https://api.plantera.io.vn` |
| Trang web tĩnh (`web/`: privacy, delete-account, assetlinks, trang mời `/j/...`) | Vercel project `planterago-web`, `https://plantera.io.vn` |
| Database | Neon Postgres (Singapore), project `planterago`, nhánh `production` |
| Migration | **Tự chạy** bằng GitHub Actions `.github/workflows/migrate.yml` khi merge file mới trong `backend/migrations/**` vào `main` |
| CI | `.github/workflows/ci.yml` chạy format, analyze, test Flutter và ruff, pytest backend (Postgres 16) cho mọi PR và `main`. **Chỉ merge khi CI xanh** |
| Ảnh | Cloudflare R2 bucket `planterago-media`, `https://media.plantera.io.vn` (**công khai**: không dùng cho dữ liệu nhạy cảm) |
| Email (quên mật khẩu) | Resend, tên miền `plantera.io.vn` |
| Bản đồ, tìm địa điểm, chỉ đường | **VIETMAP** (Google Maps Platform không thanh toán được ở Việt Nam). Bản đồ dùng **ô ảnh raster** `maps.vietmap.vn/maps/tiles/tm/{z}/{x}/{y}@2x.png`; ô vector của VIETMAP bị mã hoá, MapLibre không đọc được |
| Đăng nhập Google | Google Cloud project `planterago-2005`. OAuth client Web `740772978978-17e5bqtcmb7hkcje98idjllhiqv5ufih`; client Android cho upload key (SHA-1 `A1:62:77:…:9C:CA`), 2 máy debug, và **khoá ký của Play SHA-1 `C0:81:D3:05:7E:AB:45:54:FB:B6:18:46:F3:90:9C:BB:A2:B3:73:47`** (lấy ở cột *Khoá cổ điển*, không phải khoá hậu lượng tử) |
| App Links | `web/.well-known/assetlinks.json` có SHA-256 của upload key và của khoá Play (`2F:18:26:…:77:24`) |

Deploy: **merge vào `main` là Vercel tự triển khai** cả backend lẫn web.

## 4. Bản đồ code

- `lib/features/`: `auth`, `trips` (danh sách, form tạo/sửa, lịch chọn ngày), `itinerary` (chi tiết chuyến, lịch trình theo ngày, đồng bộ 15 giây qua `/changes`, cache offline 5 chuyến), `map` (MapLibre + VIETMAP, tuyến đường), `places` (tìm địa điểm, ghim bản đồ, bản đồ xem trước), `members` (mời bằng link/mã phòng, quyền owner/editor/viewer), `packing` (đồ cần mang), `provinces` (bản đồ 34 tỉnh đã đến), `profile`.
- `lib/core/`: `config.dart` (dart-define, URL), `router`, `theme`, `api`, `update/update_check.dart` (Play in-app update).
- `backend/app/modules/`: `auth`, `users`, `trips`, `invites`, `itinerary`, `packing`, `places` (VIETMAP), `routes` (VIETMAP), `media` (R2). Mỗi module có `router.py`, `service.py`, `schemas.py`. Model ở `backend/app/models.py`. Quyền theo chuyến: `require_trip_role("viewer"|"editor")` trong `app/core/deps.py`.
- Tài liệu: `docs/danh-gia-chuc-nang.md` (đánh giá 13 chức năng và lộ trình), `docs/play-release.md`, `docs/deploy-vercel.md`, `docs/e2e-checklist.md`, `design/store/` (nội dung trang cửa hàng).

## 5. Quy ước làm việc

- Mỗi thay đổi: nhánh mới → commit (tiếng Anh, kiểu `feat:`/`fix:`) → PR → merge vào `main`. Không commit khoá, `.env`, `android/key.properties`, `HANDOFF.md`, `huong-dan-tung-buoc.md`.
- Trước khi merge, bắt buộc:
  - `dart format --page-width 100 lib test integration_test`
  - `flutter analyze` sạch, `flutter test` qua hết (hiện 84 test)
  - Backend: `uv run ruff format . && uv run ruff check .` và `uv run pytest` (cần DB thử, xem mục 6; hiện 272 test)
- Migration mới: `backend/migrations/versions/00NN_ten.py`, nối tiếp số cuối (**hiện là 0010**).
- Mỗi bản tải lên Play: **tăng `version:` trong `pubspec.yaml`** (số sau dấu `+` phải tăng; hiện `1.0.9+10`).
- Chức năng mới phải có test (widget test với repository giả; backend test tích hợp trong `backend/tests/integration/`).

## 6. Máy dev (Windows)

- Database thử: Docker Desktop, cổng **5433**: `$env:PLANTERAGO_DB_PORT="5433"; docker compose -f infra/docker-compose.yml up -d --wait db`
  - Docker hay báo *"unexpected error"* khi mở: tắt Docker, xoá file `C:\Users\admin\AppData\Local\Docker\run\dockerInference`, mở lại. **Không bấm Reset to factory defaults.**
- Test backend: `$env:TEST_DATABASE_URL="postgresql+asyncpg://planterago:planterago_dev_only@localhost:5433/planterago_test"; uv run pytest`
- Backend chạy thử (dữ liệu giả cho email/ảnh/địa điểm): `Set-Location backend; .\run-dev.ps1` → `http://localhost:8000`
- Emulator: `Medium_Phone_API_37.0`. Bản debug tự gọi `http://10.0.2.2:8000`, bản release gọi production.
- Test đầu-cuối: `flutter drive -d emulator-5554 --driver=test_driver/integration_test.dart --target=integration_test/e2e_test.dart --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1`
  - Bản đồ hiện màu đen trong e2e là do công cụ chụp màn hình, không phải lỗi app.
  - Chuyển tab xong phải chờ ~1 giây rồi mới thao tác, nếu không cú bấm rơi vào tab khác.
- Build cho Play: `flutter build appbundle --release --dart-define=VIETMAP_TILE_KEY=<khoá tilemap VIETMAP>`. **Hỏi chủ dự án khoá này, không ghi vào repo.** Kiểm tra chữ ký: SHA-1 của file phải là upload key `A1:62:77:…`.

## 7. Lịch sử phiên bản

| Bản | Nội dung chính |
|---|---|
| 1.0.1 | Giao diện mới, bản đồ VIETMAP raster, link mời mở thẳng app |
| 1.0.2 | Không chọn được ngày quá khứ, chuyến đi tối đa 365 ngày |
| 1.0.3 | Tab **Đồ mang**, tổng chi phí dự kiến theo ngày/chuyến, giờ mặc định của mục mới theo mục cuối ngày, lịch chọn ngày dạng tháng gọn |
| 1.0.4 | Tự báo cập nhật trong app (Play in-app update), bản đồ xem trước địa điểm đã chọn + xem lớn/dời ghim |
| 1.0.5 | Sửa lỗi nhỏ sau khi kiểm thử (nút ghim theo tên, khung chi tiết cuộn được) |
| 1.0.6 | Tab **Chi tiêu** (quỹ chung + ghi khoản chi, không chia tiền/nợ để tránh nhóm ứng dụng tài chính), ô tiền tự thêm dấu chấm, Đồ mang/Chi tiêu tự đồng bộ 15 giây, bỏ quyền `ACCESS_FINE_LOCATION` |
| 1.0.7 | Viền tỉnh trên bản đồ (chỉ khi nhìn cả tỉnh), mã QR trong lời mời, hộp thoại báo cập nhật tiếng Việt, hỏi "Bỏ thay đổi?" khi đóng form, vẽ lại bản đồ khi quay lại app |
| 1.0.8 | Tab **Nhật ký** (bài viết + tối đa 6 ảnh, gắn điểm lịch trình) và nút **Xuất PDF** lịch trình (font Roboto nhúng, chạy cả khi mất mạng) |
| 1.0.9 | Sửa sau rà soát: sửa được bài nhật ký khi mục gắn kèm đã xoá/chuyến rút ngắn, ảnh không dùng chung giữa các bài, xoá ảnh tải lên rồi bỏ dở, form không đóng khi vuốt xuống, PDF bỏ emoji và cho tới 500 trang, CI chạy test cho mọi PR |

## 8. Việc tiếp theo (theo thứ tự)

Đã xong: #1 tìm địa điểm, #2 tuyến đường, #4 đồ mang, #6 quỹ chi tiêu, #9 nhật ký, #10 PDF. Đã bỏ: #3 AI gợi ý, #5 vé/mã đặt phòng, #7 chia tiền (dễ bị xếp vào ứng dụng tài chính), #11 cộng đồng.

1. **~29/12: soạn và nộp đơn phát hành chính thức** (bảng câu hỏi về thử nghiệm kín: số người thử, góp ý đã nhận, đã sửa gì; dùng lịch sử phiên bản ở mục 7). Từ lúc này chỉ sửa lỗi.
2. Nếu còn thời gian trước đó: #13 Nhắc giờ (thông báo cục bộ, Android 13+ cần quyền `POST_NOTIFICATIONS`, không xin `SCHEDULE_EXACT_ALARM`).
3. Sau khi lên chính thức: #8 Đề xuất + 👍, #12 Nhân bản chuyến đi.
4. **Không thêm**: mã QR/số tài khoản ngân hàng, nhắc nợ, ví điện tử, "ai nợ ai" (đẩy app vào nhóm tài chính, duyệt khắt khe).

## 9. Việc còn treo và giới hạn đã biết

- **Đăng nhập Google trên bản tải từ CH Play:** đã sửa SHA-1 khoá Play thành `C0:81:…` trong OAuth client "PlanteraGo Android (Play)". Chủ dự án **chưa xác nhận** đã chạy.
- Ảnh (R2) ở địa chỉ công khai khó đoán; trang quyền riêng tư đã ghi rõ.
- Mở bằng emulator đôi khi màn hình đen sau khi mở đa nhiệm (lỗi đồ hoạ emulator); chưa thấy trên máy thật.
- `todayProvider` tính một lần lúc mở app; để app chạy qua nửa đêm thì "hôm nay" bị cũ.
- Chưa thử được tự báo cập nhật trên máy thật (cần bản cài từ Play và có bản mới hơn).
- Bản đồ đi bộ là ước tính (VIETMAP không có chế độ đi bộ).

## 10. Mẹo kỹ thuật đã gặp

- MapLibre: `annotationOrder` phải để symbol trên circle (số trên ghim); bản đồ dùng `EagerGestureRecognizer` để kéo bản đồ không chuyển tab; xem trước trong form thì bọc `IgnorePointer`.
- Gõ tiếng Việt có dấu vào emulator bằng adb: đặt bộ nhớ tạm trên Windows (`Set-Clipboard`), nhấn giữ ô nhập rồi bấm "Dán". `adb input text` chỉ gõ được không dấu.
- Khoá ký Play có hai loại trên trang *Ký ứng dụng*: Google Sign-In và App Links dùng **khoá cổ điển**.
