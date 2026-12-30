# Phát hành PlanteraGo lên Google Play

Tài liệu cho chủ dự án: ký app, build `.aab`, khai báo trên Play Console, thử nghiệm kín và phát hành chính thức. Package: `com.planterago.app`.

## 1. Tạo upload key (chỉ làm một lần)

Upload key dùng để ký bản bạn tải lên Play. Google ký lại bản phát hành bằng **khoá ký ứng dụng** do Play giữ (Play App Signing), nên mất upload key vẫn xin cấp lại được, nhưng rất phiền. **Không đưa keystore hay mật khẩu vào git.**

PowerShell, lưu keystore **ngoài thư mục dự án**:

```powershell
keytool -genkey -v -keystore $env:USERPROFILE\keys\planterago-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

(`keytool` có trong JDK của Android Studio: `<Android Studio>\jbr\bin\keytool.exe`.) Nhớ mật khẩu keystore và mật khẩu khoá, cất bản sao keystore và mật khẩu ở nơi an toàn (trình quản lý mật khẩu, ổ đĩa sao lưu).

Tạo `android/key.properties` (đã có trong `.gitignore`):

```properties
storePassword=<mật khẩu keystore>
keyPassword=<mật khẩu khoá>
keyAlias=upload
storeFile=C:/Users/<bạn>/keys/planterago-upload.jks
```

Task 21 nối file này vào `android/app/build.gradle.kts`: có `key.properties` thì bản release ký bằng upload key, không có thì ký debug để chạy thử.

Xem vân tay (SHA-1 cho Google Cloud, SHA-256 cho App Links):

```powershell
keytool -list -v -keystore $env:USERPROFILE\keys\planterago-upload.jks -alias upload
```

## 2. Build bản phát hành

```powershell
flutter build appbundle --release --dart-define=API_BASE_URL=https://<API_DOMAIN>/api/v1 --dart-define=GOOGLE_WEB_CLIENT_ID=<web client id> --dart-define=VIETMAP_TILE_KEY=<khoá tilemap>
```

File ra ở `build/app/outputs/bundle/release/app-release.aab`. Mỗi lần tải lên phải tăng `version` trong `pubspec.yaml` (ví dụ `1.0.0+1` → `1.0.1+2`, số sau dấu `+` là versionCode). targetSdk theo mặc định của Flutter (36).

## 3. Tạo ứng dụng trên Play Console

1. Tạo ứng dụng: tên **PlanteraGo**, ngôn ngữ mặc định Tiếng Việt, loại Ứng dụng, Miễn phí.
2. **Play App Signing:** khi tải bản đầu tiên, chọn để Google quản lý khoá ký. Sau đó vào *Kiểm tra tính toàn vẹn của ứng dụng → Ký ứng dụng* để lấy:
   - SHA-1 của khoá ký ứng dụng → thêm vào khoá Android và OAuth client Android trên Google Cloud (`docs/deploy.md` mục 5).
   - SHA-256 → thay `SHA256_FINGERPRINT` trong `web/.well-known/assetlinks.json` rồi deploy lại web.
3. Trang thông tin trên cửa hàng:
   - Mô tả ngắn (≤ 80 ký tự), ví dụ: *Cùng nhóm lên lịch trình du lịch theo giờ, chia sẻ bằng link hoặc mã phòng.*
   - Mô tả đầy đủ: tạo chuyến đi, mời bạn với quyền Chỉnh sửa/Chỉ xem, lịch trình theo giờ, tìm địa điểm nổi bật, bản đồ và tuyến đường, bản đồ tỉnh đã đến.
   - Icon 512×512: `design/export/play_store_512.png` (tạo bằng công cụ trong `design/`).
   - Ảnh nổi bật 1024×500, ít nhất 2 ảnh chụp màn hình điện thoại.
4. Chính sách ứng dụng (mục *Nội dung ứng dụng*):
   - **Chính sách quyền riêng tư:** `https://<WEB_DOMAIN>/privacy`.
   - **Quảng cáo:** Không có quảng cáo.
   - **Quyền truy cập ứng dụng:** cần đăng nhập → cung cấp một tài khoản thử (email + mật khẩu) cho người duyệt, có sẵn một chuyến đi mẫu.
   - **Đối tượng mục tiêu:** 13 tuổi trở lên (không nhắm tới trẻ em).
   - **Xoá tài khoản:** có xoá trong app; URL web `https://<WEB_DOMAIN>/delete-account`.
   - **Xếp hạng nội dung:** mục 5. **An toàn dữ liệu:** mục 4.
   - Ứng dụng tin tức, theo dõi sức khoẻ, chính phủ, tài chính: chọn Không.

## 4. Bản nháp khai báo An toàn dữ liệu

Trả lời chung:

| Câu hỏi | Trả lời |
|---|---|
| Ứng dụng có thu thập hoặc chia sẻ dữ liệu người dùng thuộc các loại bắt buộc không? | Có |
| Mọi dữ liệu có được mã hoá khi truyền không? | Có (HTTPS) |
| Người dùng có thể yêu cầu xoá dữ liệu không? | Có (trong app và URL web) |

Các loại dữ liệu (không có loại nào được **chia sẻ** theo định nghĩa của Google: VIETMAP (bản đồ, địa điểm, chỉ đường), đăng nhập Google, Cloudflare, nhà cung cấp email và máy chủ xử lý dữ liệu thay mặt chúng ta với vai trò nhà cung cấp dịch vụ):

| Loại dữ liệu | Thu thập | Bắt buộc? | Mục đích | Xử lý tạm thời? |
|---|---|---|---|---|
| Thông tin cá nhân → **Email** | Có | Bắt buộc | Chức năng ứng dụng, Quản lý tài khoản | Không |
| Thông tin cá nhân → **Tên** (tên hiển thị) | Có | Bắt buộc | Chức năng ứng dụng, Quản lý tài khoản | Không |
| Thông tin cá nhân → **Mã nhận dạng người dùng** (ID tài khoản) | Có | Bắt buộc | Chức năng ứng dụng, Quản lý tài khoản | Không |
| Ảnh và video → **Ảnh** (ảnh đại diện, ảnh bìa) | Có | Không bắt buộc | Chức năng ứng dụng | Không |
| Vị trí → **Vị trí gần đúng** | Có | Không bắt buộc | Chức năng ứng dụng (tìm địa điểm gần) | Có |
| Hoạt động trong ứng dụng → **Nội dung khác do người dùng tạo** (chuyến đi, lịch trình, ghi chú) | Có | Bắt buộc | Chức năng ứng dụng | Không |
| Hoạt động trong ứng dụng → **Lịch sử tìm kiếm trong ứng dụng** (từ khoá tìm địa điểm) | Có | Không bắt buộc | Chức năng ứng dụng | Có |

Ghi chú để giữ khai báo đúng sự thật:

- **Vị trí gần đúng:** app chỉ xin quyền vị trí khi người dùng bấm "vị trí của tôi", và chỉ gửi toạ độ lên server khi tìm địa điểm gần đó (không lưu lịch sử). Nếu app gửi toạ độ chính xác của người dùng, chọn thêm **Vị trí chính xác**.
- **Lịch sử tìm kiếm:** server chỉ cache câu tìm kiếm trong bộ nhớ 15 phút, không gắn với người dùng; nếu sau này lưu lại thì đổi "Xử lý tạm thời" thành Không.
- Đợt 2 thêm thông báo đẩy (Firebase) và ảnh nhật ký: khi đó phải cập nhật thêm **Mã nhận dạng thiết bị hoặc mã khác** và ảnh.
- Chưa dùng công cụ phân tích hay báo lỗi (Crashlytics…). Nếu thêm, phải khai báo **Thông tin và hiệu suất của ứng dụng**.

## 5. Xếp hạng nội dung (bảng câu hỏi IARC)

- Danh mục: **Tất cả các loại khác** (không phải trò chơi, không phải mạng xã hội công khai).
- Bạo lực, tình dục, ngôn từ thô tục, chất cấm, cờ bạc: **Không**.
- Người dùng có tương tác hoặc trao đổi nội dung với nhau không? **Có**: thành viên trong cùng chuyến đi cùng xem và sửa lịch trình (chỉ trong nhóm được mời, không có trò chuyện công khai).
- Chia sẻ vị trí với người dùng khác? **Không** (chỉ chia sẻ địa điểm trong lịch trình, không chia sẻ vị trí hiện tại).
- Mua hàng kỹ thuật số? **Không**.

Kết quả dự kiến: 3+/Mọi người, có nhãn "Người dùng tương tác".

## 6. Thử nghiệm kín: 12 người, 14 ngày (bắt buộc với tài khoản cá nhân mới)

Tài khoản nhà phát triển cá nhân tạo sau tháng 11/2023 phải chạy thử nghiệm kín với **ít nhất 12 người thử đã chọn tham gia, liên tục 14 ngày** mới được xin phát hành chính thức.

1. Chuẩn bị danh sách 12–15 Gmail (nên dư vài người phòng có người rời).
2. *Thử nghiệm → Thử nghiệm kín → Tạo bản phát hành*: tải `app-release.aab`, ghi chú phát hành.
3. *Người thử nghiệm*: tạo danh sách email, thêm link phản hồi (email hoặc nhóm chat).
4. Gửi **link tham gia** cho người thử. Mỗi người phải mở link, bấm **Trở thành người thử nghiệm**, rồi cài app từ Play bằng đúng tài khoản Google đó.
5. Kiểm tra trong *Thử nghiệm kín → Người thử nghiệm*: số người đã tham gia ≥ 12. Bộ đếm 14 ngày chỉ chạy khi đủ người.
6. Trong 14 ngày: nhắc người thử mở app vài lần, tạo chuyến đi, mời nhau, góp ý. Sửa lỗi và tải bản mới (tăng versionCode) nếu cần; người thử không cần rời khỏi chương trình.
7. Đủ 14 ngày: *Bảng điều khiển → Đăng ký quyền truy cập bản phát hành chính thức*, trả lời các câu hỏi về quá trình thử (bao nhiêu người, góp ý gì, đã sửa gì).
8. Được duyệt: *Bản phát hành chính thức → Tạo bản phát hành*, chọn quốc gia **Việt Nam**, có thể phát hành theo tỷ lệ (ví dụ 20% rồi tăng dần).

## 7. Danh sách kiểm tra trước mỗi lần tải bản lên

Khi triển khai điều khoản lần đầu, kiểm tra trang `/terms`, chạy migration `0015` rồi triển khai API
và kiểm tra `GET /api/v1/me` với tài khoản thử. Tài khoản cũ chưa có xác nhận. Bản 1.0.10
không có màn hình đồng ý nên người dùng chưa xác nhận sẽ cần cập nhật ứng dụng để chia sẻ nội dung.
Khi thay đổi quy tắc, tăng phiên bản trong `web/terms.html` và `backend/app/core/terms.py` cùng đợt.
Ứng dụng gửi phiên bản đã hiển thị đến `POST /api/v1/me/terms/accept` sau khi người dùng xác nhận.

- [ ] Backend production chạy (`docs/deploy.md` mục 9), app build với `API_BASE_URL` của production.
- [ ] Đã tăng `version` trong `pubspec.yaml`.
- [ ] `flutter analyze` và `flutter test` không lỗi; backend `uv run pytest -q` xanh.
- [ ] Bản `.aab` ký bằng upload key (không phải debug).
- [ ] Thử trên máy thật: đăng nhập email và Google, tạo chuyến đi, mời bằng mã và link, bản đồ và tuyến đường, xoá tài khoản.
- [ ] Trang `/terms`, `/privacy`, `/delete-account`, `/.well-known/assetlinks.json` truy cập được.
- [ ] Đối chiếu phiên bản ở đầu `/terms` với phiên bản máy chủ ghi nhận khi người dùng đồng ý. Kiểm tra cả tài khoản cũ, đăng ký email và đăng nhập Google trước khi tạo nội dung hoặc tải ảnh.
- [ ] Thử báo cáo nội dung và thành viên ngay trong ứng dụng, kiểm tra nơi tiếp nhận và xử lý. Xác nhận có người theo dõi hộp thư liên hệ trên `/terms`.
- [ ] Khai báo An toàn dữ liệu vẫn đúng với tính năng của bản này.
