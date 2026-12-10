# PlanteraGo – Thiết kế đợt 1 (bản lên CH Play)

Ngày: 2026-12-10 · Trạng thái: chờ duyệt

## 1. Mục đích và lý do

PlanteraGo là app Android (Flutter) giúp **một nhóm bạn cùng lên lịch trình du lịch trong Việt Nam** và chia sẻ hành trình với nhau. Chủ dự án cần **đưa app lên CH Play nhanh nhất có thể**, với người dùng thật. Vì vậy 20 tính năng được chia làm 3 đợt. Tài liệu này mô tả **đợt 1**: phần lõi đủ hữu ích để phát hành, và là nền cho đợt 2 (việc chung của nhóm) và đợt 3 (AI, nhật ký, PDF, cộng đồng).

**Thành công khi:** app qua được xét duyệt của Google Play. Một người tạo chuyến đi, mời bạn vào bằng link hoặc mã phòng. Cả nhóm cùng xem lịch trình theo giờ, người có quyền chỉnh sửa thì sửa được. Lịch trình hiện trên Google Maps kèm tuyến đường trong ngày.

## 2. Phạm vi

### Mục tiêu (đợt 1)
1. Đăng ký tài khoản bằng email và mật khẩu.
2. Đăng nhập bằng Email hoặc Google.
3. Quên mật khẩu (mã gửi qua email) và đổi mật khẩu.
4. Xoá tài khoản, cả trong app lẫn qua trang web (Google Play bắt buộc).
5. Hồ sơ cá nhân (tên, ảnh đại diện) và **bản đồ 34 tỉnh/thành đã đặt chân đến**.
6. Tạo chuyến đi: tên, điểm đến (tỉnh/thành và địa điểm cụ thể), ngày bắt đầu và kết thúc, ảnh bìa.
7. Mời bạn bè qua link hoặc mã phòng. Phân quyền **Chỉnh sửa / Chỉ xem**.
8. Lịch trình chi tiết từng ngày: timeline theo giờ với các loại tham quan, ăn uống, di chuyển, lưu trú, khác.
9. Tìm địa điểm du lịch và quán ăn nổi bật (Google Places), gắn tọa độ lên bản đồ hành trình.
10. Xem tuyến đường giữa các điểm trong một ngày trên bản đồ.
11. Các yêu cầu của Play: trang chính sách quyền riêng tư, nội dung khai báo an toàn dữ liệu, ký bản phát hành.

### Không làm trong đợt 1
- Mọi tính năng của đợt 2 và đợt 3: checklist, kho vé, quỹ chung, chia tiền, bình chọn, thông báo đẩy, AI, nhật ký, PDF, cộng đồng, clone.
- Đồng bộ tức thì qua websocket. Đợt 1 dùng làm mới định kỳ (mục 6.5).
- Dùng app khi không có mạng (đợt 3 có xuất PDF cho việc này). Chỉ lưu tạm để mở lại nhanh, không cho sửa khi mất mạng.
- Bắt buộc xác minh email khi đăng ký.
- iOS. Code Flutter giữ khả năng chạy iOS nhưng chưa phát hành, chưa kiểm thử.
- Chuyến đi ở nước ngoài, ngoại tệ, đa ngôn ngữ (giao diện chỉ tiếng Việt).

### Những điều tuyệt đối tránh (thất bại dù app vẫn "chạy")
- Người ngoài xem được chuyến đi mà họ không được mời, hoặc người "Chỉ xem" sửa được dữ liệu.
- Hai thành viên cùng sửa mà một người âm thầm mất thay đổi.
- App bị Google Play từ chối vì thiếu xoá tài khoản, thiếu chính sách quyền riêng tư, hoặc khai báo dữ liệu sai.
- Lộ khoá API của Google Maps phía server, hoặc hoá đơn Google Cloud tăng vọt.

## 3. Ràng buộc
- **Làm nhanh:** dùng lại bộ khung và quy ước của `D:\HotelManageApp`, chỉ thêm thư viện khi thật cần.
- **Chỉ Việt Nam:** múi giờ `Asia/Ho_Chi_Minh`, tìm kiếm giới hạn `regionCode=VN`, `languageCode=vi`. Danh sách đơn vị hành chính dùng **34 tỉnh/thành sau sáp nhập (hiệu lực 01/07/2025)**.
- **Tài khoản của chủ dự án** (Claude không tự tạo được): VPS và tên miền, PostgreSQL managed, Google Cloud (Maps SDK, Places API (New), Routes API, OAuth client cho Google Sign-In), dịch vụ gửi email (SMTP hoặc Resend), Cloudflare R2, Google Play Console.
- **Lưu ý về thời gian lên store:** tài khoản Play Console cá nhân mới phải chạy **thử nghiệm kín với ít nhất 12 người trong 14 ngày** trước khi được phát hành chính thức. Nên tạo tài khoản và bắt đầu thử nghiệm kín càng sớm càng tốt, song song với việc hoàn thiện app.
- Ổ C: gần đầy: mọi công cụ, cache và build để trên ổ D:.

## 4. Các phương án đã cân nhắc

| Phương án | Ưu | Nhược | Kết luận |
|---|---|---|---|
| A. Firebase (Auth, Firestore, Storage, FCM) | Nhanh nhất, đồng bộ tức thì có sẵn | Phụ thuộc Google, truy vấn kém linh hoạt, chi phí tăng theo số người dùng | Không chọn |
| B. Supabase | Có SQL, đăng nhập và realtime | Push vẫn phải qua FCM, AI phải tự viết hàm | Không chọn |
| **C. Tự viết backend FastAPI + PostgreSQL** | Kiểm soát hoàn toàn, dùng lại kinh nghiệm và code của HotelManageApp | Phải tự làm đăng nhập, triển khai và vận hành | **Chủ dự án chọn** |

Về bản đồ: **Google Maps** (chủ dự án chọn), không dùng Goong hay OpenStreetMap. Lý do: dữ liệu quán ăn và địa điểm ở Việt Nam tốt nhất, có plugin Flutter chính thức.

## 5. Kiến trúc

```
App Flutter (Android) ──HTTPS──▶ Caddy ── api.<domain> ─▶ backend (FastAPI) ─▶ PostgreSQL
        │                               └─ <domain>/j/<token>, /privacy, /delete-account (trang web tĩnh/backend)
        │                                         backend ─▶ Google Places / Routes API (khoá server)
        ├─ Google Maps SDK (khoá Android, giới hạn theo package + SHA-1)     backend ─▶ SMTP/Resend
        └─ tải ảnh lên thẳng R2 bằng URL ký sẵn do backend cấp              backend ─▶ Cloudflare R2
```

### 5.1 Cấu trúc thư mục (quyết định của Claude)
Giữ app Flutter ở gốc `D:\PlanteraGo` như hiện tại (tránh làm hỏng đường dẫn và cấu hình IDE). Thêm:
- `backend/`: FastAPI, theo bố cục của `HotelManageApp/backend-api` (`app/core`, `app/modules/<module>`, `migrations/`, `tests/`, `pyproject.toml` dùng uv, ruff, pytest).
- `infra/`: `docker-compose.yml` (chạy local: Postgres và backend), `docker-compose.prod.yml`, Caddyfile.
- `web/`: trang tĩnh cho chính sách quyền riêng tư, yêu cầu xoá tài khoản, trang đích của link mời, và `assetlinks.json` cho Android App Links.
- `docs/`: thiết kế, hướng dẫn triển khai, hướng dẫn phát hành lên Play.

### 5.2 Backend
- Python 3.12, FastAPI, Pydantic v2, SQLAlchemy 2 async với asyncpg, Alembic, structlog, argon2-cffi (băm mật khẩu), PyJWT, google-auth (xác thực token Google), httpx (gọi Google API), boto3 hoặc aioboto3 (ký URL cho R2).
- Các module: `auth`, `users` (hồ sơ, tỉnh đã đến), `trips` (chuyến đi, thành viên, lời mời), `itinerary` (mục lịch trình), `places` (proxy Places API kèm cache), `routes` (proxy Routes API kèm cache), `media` (URL tải lên).
- Lỗi trả về một dạng thống nhất `{ "error": { "code", "message" } }`, message bằng tiếng Việt để app hiện thẳng.
- Giới hạn tần suất gọi (theo IP và theo người dùng) cho các API đăng nhập, quên mật khẩu, tìm kiếm địa điểm và tuyến đường.

### 5.3 App Flutter (quyết định của Claude, giống HotelManageApp)
- `flutter_riverpod` (quản lý trạng thái), `dio` (gọi API, interceptor tự làm mới token), `go_router` (điều hướng, deep link), `flutter_secure_storage` (lưu token), `google_sign_in`, `google_maps_flutter`, `image_picker` và `cached_network_image`, `app_links` (mở link mời), `share_plus` (chia sẻ link mời), `intl` (định dạng ngày giờ tiếng Việt).
- Bố cục `lib/core/` (theme, api client, router, lỗi) và `lib/features/<tính năng>/` (data, providers, màn hình). Giữ nguyên splash và theme màu hiện có.

## 6. Thiết kế chi tiết

### 6.1 Tài khoản và đăng nhập
- **Đăng ký:** email, mật khẩu (tối thiểu 8 ký tự), tên hiển thị. Email lưu chữ thường và là duy nhất.
- **Đăng nhập email:** trả về access token (JWT, 15 phút) và refresh token (ngẫu nhiên, 30 ngày, lưu dạng băm, **xoay vòng** mỗi lần dùng). Nếu một refresh token đã thu hồi bị dùng lại thì thu hồi cả chuỗi của thiết bị đó.
- **Đăng nhập Google:** app lấy `idToken`, backend xác thực (đúng `aud` là client ID của mình, email đã xác minh). Tìm người dùng theo `google_sub`. Nếu chưa có mà email đã tồn tại thì **liên kết** vào tài khoản đó (email Google đã được xác minh). Nếu chưa có gì thì tạo tài khoản mới, không có mật khẩu.
- **Quên mật khẩu:** nhập email, gửi mã 6 số (hết hạn sau 15 phút, tối đa 5 lần nhập sai, lưu dạng băm). Luôn trả "đã gửi nếu email tồn tại" để không lộ email nào đã đăng ký. Nhập đúng mã thì đặt mật khẩu mới và thu hồi mọi refresh token.
- **Đổi mật khẩu:** phải nhập mật khẩu cũ. Tài khoản chỉ đăng nhập Google thì có thể "đặt mật khẩu" lần đầu.
- **Đăng xuất:** thu hồi refresh token của thiết bị.
- **Xoá tài khoản:** trong app (phải xác nhận lại bằng mật khẩu hoặc đăng nhập Google lại) và qua trang web `/delete-account` (đăng nhập rồi xác nhận). Khi xoá:
  - Chuyến đi do người này làm chủ: chuyển quyền chủ cho thành viên "Chỉnh sửa" vào sớm nhất, không có thì cho thành viên vào sớm nhất. Nếu chỉ có một mình thì xoá chuyến đi.
  - Các mục lịch trình người này đã tạo vẫn giữ lại, phần "người tạo" hiển thị "Người dùng đã xoá".
  - Xoá cứng hồ sơ, token, tỉnh đã đến và ảnh đại diện trên R2.

### 6.2 Hồ sơ và bản đồ tỉnh đã đến
- Hồ sơ gồm tên hiển thị và ảnh đại diện (tải lên R2). Email chỉ để xem.
- **Bản đồ 34 tỉnh/thành** vẽ trong app (CustomPainter hoặc SVG) từ GeoJSON đã giản lược, đóng gói sẵn trong app nên không cần mạng và không tốn phí Maps. Tỉnh đã đến tô màu thương hiệu. Chạm vào một tỉnh để đánh dấu hoặc bỏ đánh dấu. Kèm bộ đếm "x/34".
- **Tự động:** khi một chuyến đi đã qua `end_date` và người dùng là thành viên, tỉnh điểm đến tự được thêm (`source=trip`). Người dùng vẫn bỏ được, và đã bỏ thì không tự thêm lại cho chính chuyến đó.
- Danh sách 34 tỉnh (mã, tên) là dữ liệu tĩnh, có cả ở backend (bảng seed) và trong app. Nguồn GeoJSON 34 tỉnh phải có giấy phép cho phép dùng thương mại. Người làm cần tìm nguồn và ghi rõ trong `docs/`.

### 6.3 Chuyến đi, thành viên và lời mời
- **Tạo chuyến đi:** tên (bắt buộc, tối đa 80 ký tự), tỉnh điểm đến (bắt buộc, 1 trong 34), địa điểm cụ thể (không bắt buộc, chọn từ Places), ngày bắt đầu và kết thúc (kết thúc không trước ngày bắt đầu, tối đa 30 ngày), ảnh bìa (không bắt buộc, nếu không có thì dùng ảnh gradient mặc định theo màu thương hiệu).
- **Vai trò:** `owner` (1 người), `editor`, `viewer`.

| Hành động | owner | editor | viewer |
|---|---|---|---|
| Xem chuyến đi, lịch trình, bản đồ | ✅ | ✅ | ✅ |
| Sửa thông tin chuyến đi, thêm/sửa/xoá mục lịch trình | ✅ | ✅ | ❌ |
| Tạo link hoặc mã mời | ✅ | ✅ (chỉ mời với quyền Chỉ xem) | ❌ |
| Đổi quyền, xoá thành viên, thu hồi lời mời, xoá chuyến đi | ✅ | ❌ | ❌ |
| Rời chuyến đi | owner phải chuyển quyền chủ trước | ✅ | ✅ |

- **Lời mời:** mỗi lời mời có `role` (editor hoặc viewer), một **mã phòng** 6 ký tự (chữ in hoa và số, bỏ các ký tự dễ nhầm 0/O/1/I) và một **token link** dài, ngẫu nhiên. Mặc định hết hạn sau 7 ngày, không giới hạn lượt dùng, và owner thu hồi được.
- **Link mời** có dạng `https://<domain>/j/<token>`, dùng Android App Links nên mở thẳng vào app. Nếu máy chưa cài app thì trang web hiện tên chuyến đi, mã phòng và nút tải từ CH Play.
- **Tham gia:** người dùng đã đăng nhập dán link hoặc nhập mã, xem trước (tên chuyến đi, chủ chuyến, ngày, số thành viên) rồi bấm "Tham gia". Nếu chưa đăng nhập thì đăng nhập xong quay lại đúng bước này. Đã là thành viên thì mở thẳng chuyến đi.

### 6.4 Lịch trình theo giờ
- Mỗi chuyến đi có các ngày từ `start_date` đến `end_date`. Màn hình chuyến đi có tab theo ngày và một timeline dọc.
- **Mục lịch trình:** ngày, giờ bắt đầu (bắt buộc), giờ kết thúc (không bắt buộc), loại (tham quan / ăn uống / di chuyển / lưu trú / khác, mỗi loại một icon và màu), tiêu đề, địa điểm (không bắt buộc, từ Places hoặc ghim tay trên bản đồ), ghi chú, chi phí dự kiến (VND, không bắt buộc, để đợt 2 dùng lại).
- Sắp xếp theo giờ bắt đầu. Các mục trùng giờ vẫn được phép, nhưng hiện cảnh báo nhẹ.
- Khi đổi ngày của chuyến đi làm một số ngày nằm ngoài khoảng mới: hỏi người dùng trước khi xoá các mục của những ngày đó, hoặc chặn thao tác cho đến khi các mục đó được dời đi.

### 6.5 Đồng bộ giữa các thành viên và sửa đồng thời
- Mỗi chuyến đi và mỗi mục lịch trình có cột `version`. Khi sửa, app gửi kèm `version` đang có. Nếu lệch thì backend trả **409** kèm bản mới nhất, app báo "Có người vừa sửa mục này" và hiện bản mới để người dùng làm lại. Không âm thầm ghi đè.
- Khi đang mở màn hình chuyến đi, app hỏi `GET /trips/{id}/changes?since=<thời điểm>` mỗi 15 giây và khi app quay lại foreground. Kéo xuống để làm mới ngay.
- Có lưu tạm (cache) chuyến đi gần nhất để mở nhanh, nhưng chỉ đọc khi mất mạng.

### 6.6 Tìm địa điểm và bản đồ hành trình
- Backend làm trung gian tới **Places API (New)**:
  - `GET /places/autocomplete?q=&lat=&lng=` (tự gợi ý, có session token).
  - `GET /places/search?q=&type=tourist_attraction|restaurant|cafe|lodging&near=` (Text Search, ưu tiên quanh tỉnh điểm đến hoặc vị trí bản đồ).
  - `GET /places/{googlePlaceId}` (chi tiết).
- Chỉ yêu cầu các trường cần thiết (FieldMask: tên, địa chỉ, tọa độ, loại, điểm đánh giá, số lượt đánh giá, một ảnh) để giữ trong bậc giá thấp. Địa điểm đã gắn vào lịch trình được lưu vào bảng `places` (place_id, tên, địa chỉ, tọa độ). Các trường khác chỉ cache ngắn hạn, theo đúng điều khoản của Google.
- "Nổi bật" = sắp theo điểm đánh giá và số lượt đánh giá của Google trong kết quả tìm kiếm.
- Ảnh địa điểm: backend trả URL ảnh qua proxy, để khoá API không lộ ra app.
- **Bản đồ hành trình** (google_maps_flutter): ghim mọi mục có tọa độ, đánh số theo thứ tự trong ngày, tô màu theo loại. Bộ lọc "Tất cả ngày / Ngày N". Chạm vào ghim để mở mục lịch trình. Người có quyền sửa có thể "Thêm từ bản đồ": nhấn giữ để ghim tay, hoặc chọn địa điểm từ kết quả tìm kiếm.

### 6.7 Tuyến đường trong ngày
- `GET /trips/{id}/days/{date}/route?mode=TWO_WHEELER|DRIVE|WALK`: backend gọi **Routes API computeRoutes** với điểm đầu, điểm cuối và các điểm giữa theo thứ tự giờ (tối đa 25 điểm), trả về polyline, tổng quãng đường, tổng thời gian, và từng chặng.
- Mặc định **xe máy (TWO_WHEELER)**, phù hợp Việt Nam. Người dùng đổi được sang ô tô hoặc đi bộ.
- Cache theo băm của (danh sách tọa độ, phương tiện) trong 24 giờ. Không gọi lại nếu lịch trình không đổi.
- App vẽ polyline trên bản đồ ngày đó, kèm thẻ tóm tắt "12,4 km · 38 phút" và thời gian di chuyển giữa từng cặp điểm trong timeline.

### 6.8 Ảnh (bìa chuyến đi, ảnh đại diện)
- App xin `POST /media/upload-url` (loại, kích thước, content-type), nhận URL ký sẵn (PUT, sống 10 phút) và key, tải ảnh thẳng lên R2, rồi gửi key khi lưu chuyến đi hoặc hồ sơ.
- App nén ảnh về cạnh dài tối đa 1600px, JPEG, dưới 2 MB trước khi tải. Backend kiểm tra content-type và giới hạn dung lượng trong chữ ký.
- Ảnh được đọc qua URL công khai của bucket, với tên file ngẫu nhiên khó đoán. Ảnh bìa không phải dữ liệu nhạy cảm.

### 6.9 Điều hướng và màn hình chính
- Thanh điều hướng dưới có 2 tab: **Chuyến đi** và **Tôi** (hồ sơ, bản đồ tỉnh đã đến, đổi mật khẩu, đăng xuất, xoá tài khoản, chính sách quyền riêng tư).
- Tab Chuyến đi: danh sách chuyến của tôi chia **Sắp tới / Đang diễn ra** và **Đã qua**. Mỗi thẻ có ảnh bìa, tên, ngày, ảnh đại diện các thành viên và nhãn vai trò của tôi. Có nút "Tạo chuyến đi" và "Nhập mã phòng".
- Màn hình chuyến đi có 3 phần: **Lịch trình** (tab theo ngày), **Bản đồ**, **Thành viên** (danh sách, vai trò, mời, thu hồi lời mời).
- Nếu đang mở một chuyến đi mà người dùng bị xoá khỏi nhóm hoặc chuyến đi bị xoá (API trả 403/404), app báo rồi quay về danh sách.

### 6.10 Giới hạn để kiểm soát chi phí Google
- Mỗi người dùng tối đa 300 lượt tìm kiếm hoặc gợi ý địa điểm và 100 lượt tính tuyến đường (không tính lượt lấy từ cache) mỗi ngày. Vượt thì báo "Hôm nay bạn đã tìm quá nhiều, thử lại ngày mai". Các con số này đặt được qua biến môi trường.
- Chủ dự án nên đặt thêm hạn mức (quota) và cảnh báo ngân sách trên Google Cloud. Hướng dẫn có trong `docs/deploy.md`.

## 7. Dữ liệu (PostgreSQL)

```
users(id uuid pk, email citext unique, password_hash null, google_sub unique null,
      display_name, avatar_key null, created_at, updated_at)
refresh_tokens(id, user_id fk, token_hash unique, device_label, expires_at, revoked_at, replaced_by)
password_reset_codes(id, user_id fk, code_hash, expires_at, attempts, used_at)
provinces(code pk, name, slug)                       -- 34 dòng seed
visited_provinces(user_id, province_code, source manual|trip, trip_id null, created_at,
                  pk(user_id, province_code))
visited_province_dismissals(user_id, trip_id)        -- người dùng đã bỏ tỉnh tự thêm từ chuyến này
trips(id uuid, owner_id fk, name, province_code fk, destination_place_id null fk places,
      start_date, end_date, cover_key null, version int, created_at, updated_at, deleted_at null)
trip_members(trip_id, user_id, role owner|editor|viewer, joined_at, pk(trip_id, user_id))
trip_invites(id, trip_id, created_by, role editor|viewer, room_code unique, link_token_hash unique,
             expires_at, revoked_at, use_count)
places(id uuid, google_place_id unique null, name, address, lat, lng, primary_type, updated_at)
itinerary_items(id uuid, trip_id fk, day date, start_time time, end_time time null,
                kind sightseeing|food|transport|stay|other, title, place_id fk null,
                note text null, est_cost_vnd bigint null, created_by fk null, version int,
                created_at, updated_at, deleted_at null)
route_cache(key pk, payload jsonb, expires_at)
```
Mục bị xoá dùng `deleted_at`, để API `changes?since=` báo được cho các máy khác. Mọi truy vấn chuyến đi đều kiểm tra người gọi là thành viên, ở một chỗ dùng chung (dependency `require_trip_role`).

## 8. Các yêu cầu của Google Play (đợt 1)
- Xoá tài khoản trong app và qua URL web (mục 6.1).
- Trang `/privacy`: dữ liệu thu thập (email, tên, ảnh, nội dung chuyến đi, vị trí chỉ khi người dùng cho phép để hiện bản đồ), mục đích, bên thứ ba (Google Maps/Places/Routes, Cloudflare, nhà cung cấp email), cách xoá.
- Bản nháp khai báo **an toàn dữ liệu** để trong `docs/play-release.md`.
- Ký app bằng upload key do chủ dự án tạo và giữ (không đưa vào repo), phát hành dạng `.aab`, targetSdk theo mặc định của Flutter (36).
- Quyền vị trí chỉ xin khi người dùng bấm "vị trí của tôi" trên bản đồ.
- Hướng dẫn từng bước cho thử nghiệm kín (12 người, 14 ngày) trong `docs/play-release.md`.

## 9. Kiểm thử
- Backend: pytest chạy với PostgreSQL thật (docker), phủ đăng nhập (email, Google bằng token giả lập qua lớp verify có thể thay thế), quên/đổi mật khẩu, xoay vòng refresh token, **phân quyền cho từng API của chuyến đi** (owner/editor/viewer/người ngoài), lời mời (hết hạn, thu hồi, mã sai), xung đột version, xoá tài khoản và chuyển quyền chủ. Google Places/Routes, R2 và email đều có lớp giả để test không gọi mạng.
- App: widget test cho các form (đăng ký, đăng nhập, tạo chuyến, mục lịch trình) và các luồng chính với API giả. Chạy thử trên emulator: đăng ký → tạo chuyến → mời bằng mã từ tài khoản thứ hai → viewer không thấy nút sửa → thêm địa điểm → xem tuyến đường.

## 10. Những gì để người làm tự quyết
- Thiết kế giao diện chi tiết của từng màn hình, theo màu và phong cách splash/icon hiện có, Material 3.
- Tên endpoint và cấu trúc JSON cụ thể (REST, tiền tố `/api/v1`).
- Cách giản lược GeoJSON và vẽ bản đồ 34 tỉnh.
- Chia nhỏ bước triển khai, thứ tự làm và cách tổ chức code bên trong từng module.

## 11. Các quyết định Claude đã đưa ra (chủ dự án chưa duyệt riêng)
1. Giữ Flutter ở gốc repo, thêm `backend/`, `infra/`, `web/`.
2. Dùng lại stack của HotelManageApp (FastAPI, SQLAlchemy async, Alembic, uv; Riverpod, dio).
3. Access token 15 phút, refresh token 30 ngày xoay vòng. Không bắt buộc xác minh email.
4. Đăng nhập Google trùng email thì tự liên kết vào tài khoản sẵn có.
5. Editor được mời người khác, nhưng chỉ với quyền Chỉ xem.
6. Lời mời mặc định hết hạn sau 7 ngày, không giới hạn lượt dùng.
7. Đồng bộ bằng hỏi định kỳ 15 giây kèm kiểm tra version (409), chưa dùng websocket.
8. Chuyến đi tối đa 30 ngày. Phương tiện mặc định là xe máy.
9. Bản đồ tỉnh vẽ trong app từ GeoJSON, không dùng Google Maps cho phần này.
10. Ảnh lưu trên Cloudflare R2, đọc qua URL công khai với tên file ngẫu nhiên.
11. Tỉnh đã đến tự thêm khi chuyến đi kết thúc, chỉ tính tỉnh điểm đến chính (không suy ra từ từng địa điểm trong lịch trình).
12. Một chuyến đi tối đa 50 thành viên. Người đã là thành viên mà dùng lời mời có quyền cao hơn thì được nâng quyền, không bao giờ bị hạ quyền.
13. Màn hình chính có 2 tab Chuyến đi / Tôi (mục 6.9).
14. Hạn mức gọi Google mỗi người mỗi ngày: 300 lượt tìm kiếm, 100 lượt tính tuyến đường (mục 6.10).

## 12. Việc chủ dự án cần chuẩn bị (song song khi Claude làm code)
1. Tạo tài khoản Google Play Console và bắt đầu thử nghiệm kín sớm (12 người, 14 ngày).
2. Dự án Google Cloud có bật thanh toán: bật Maps SDK for Android, Places API (New), Routes API. Tạo khoá Android, khoá server và OAuth client (Android + Web) cho Google Sign-In.
3. VPS (2 vCPU / 4 GB là đủ), tên miền, PostgreSQL managed (Neon, Supabase…).
4. Cloudflare R2 bucket và dịch vụ gửi email (Resend hoặc SMTP).
Trong lúc chưa có các tài khoản này, Claude làm và kiểm thử mọi thứ ở môi trường local, với Postgres trong Docker và các lớp giả cho Google, R2, email.
