# Chạy thử toàn bộ (end-to-end)

Kiểm tra cả app và backend cùng chạy thật trước mỗi lần phát hành. Có hai cách: chạy tự động bằng `integration_test` (nhanh, có ảnh chụp từng bước), hoặc làm tay theo danh sách bên dưới.

## Chuẩn bị (máy dev Windows)

1. Mở Docker Desktop, rồi bật database (cổng 5433 nếu 5432 đã có PostgreSQL khác):

   ```powershell
   $env:PLANTERAGO_DB_PORT="5433"; docker compose -f infra/docker-compose.yml up -d --wait db
   ```

2. Chạy backend (email, ảnh, Places, Routes đều ở chế độ giả; mã khôi phục mật khẩu in ra log):

   ```powershell
   Set-Location backend; & .\run-dev.ps1
   ```

   Kiểm tra: `http://localhost:8000/api/v1/health` trả `{"status":"ok"}`.

3. Mở emulator Android:

   ```powershell
   flutter emulators --launch Medium_Phone_API_37.0
   ```

## Cách 1: tự động

```powershell
flutter drive -d emulator-5554 --driver=test_driver/integration_test.dart --target=integration_test/e2e_test.dart --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
```

Kịch bản `integration_test/e2e_test.dart` làm đúng các bước dưới đây với hai tài khoản mới (email có dấu thời gian), chụp ảnh vào `build/e2e_screenshots/`. Bước khôi phục mật khẩu chỉ đi tới chỗ nhập mã; phần còn lại kiểm bằng `curl` với mã lấy từ log backend:

```powershell
curl.exe -s -X POST http://localhost:8000/api/v1/auth/password/reset -H "Content-Type: application/json" -d '{\"email\":\"<email A>\",\"code\":\"<mã trong log>\",\"new_password\":\"matkhaumoi1\"}'
```

## Cách 2: làm tay

Dùng hai tài khoản A và B (có thể dùng hai emulator, hoặc đăng xuất/đăng nhập lại).

- [ ] A đăng ký → danh sách chuyến đi trống có "Tạo chuyến đi" và "Nhập mã phòng".
- [ ] A tạo chuyến đi (tên, tỉnh Lâm Đồng, 3 ngày) → vào màn hình chuyến đi, tab ngày "Ngày 1 · …".
- [ ] A thêm mục "Ăn sáng bánh căn" 08:00 → hiện trên timeline.
- [ ] A vào Thành viên → "Mời bạn bè" → quyền Chỉ xem → "Tạo lời mời" → thấy mã phòng 6 ký tự và link.
- [ ] B đăng ký → "Nhập mã phòng" (gõ chữ thường cũng được) → xem trước → "Tham gia".
- [ ] B (Chỉ xem) không thấy nút "Thêm mục" và nút sửa chuyến đi; chạm mục chỉ xem chi tiết.
- [ ] A đổi B thành Chỉnh sửa (menu ⋮ ở Thành viên).
- [ ] B thêm mục "Cà phê của Bình" → A thấy mục này trong vòng 15 giây (hoặc kéo xuống để làm mới).
- [ ] Hai người cùng sửa một mục: người lưu sau thấy "Có người vừa sửa mục này" và nội dung mình vừa nhập.
- [ ] A rút ngắn chuyến đi để mất ngày có mục → hộp thoại hỏi xoá các mục đó → đồng ý → mục biến mất.
- [ ] Tab Bản đồ mở được (bản đồ VIETMAP khi có `VIETMAP_TILE_KEY`, không có thì bản đồ demo); có địa điểm thì thấy ghim đánh số và tuyến đường "x km · y phút".
- [ ] Tắt mạng emulator, mở lại chuyến đi → "Đang xem bản lưu tạm – không có mạng", không sửa được.
- [ ] Quên mật khẩu cho A: nhập email → lấy mã 6 số trong log backend → đặt mật khẩu mới → đăng nhập bằng mật khẩu mới.
- [ ] Tab Tôi: đổi tên, bản đồ tỉnh đã đến (chạm để đánh dấu, "Đã đến x/34"), "Chính sách quyền riêng tư" mở trình duyệt.
- [ ] B xoá tài khoản (nhập mật khẩu, xác nhận) → về màn đăng nhập; đăng nhập B báo sai thông tin.
- [ ] A mở lại chuyến đi → vẫn còn, Thành viên chỉ còn A; mục do B tạo hiện "Người dùng đã xoá".
- [ ] Link mời `https://<tên miền>/j/<token>` (khi đã có tên miền và `assetlinks.json`) mở thẳng app.

## Trước khi tải lên Google Play

- [ ] `flutter build appbundle --release -PwebDomain=<tên miền> --dart-define=API_BASE_URL=https://<API_DOMAIN>/api/v1 --dart-define=GOOGLE_WEB_CLIENT_ID=<web client id> --dart-define=PUBLIC_WEB_URL=https://<tên miền>` ký bằng upload key (có `android/key.properties`).
- [ ] Làm lại danh sách trên với backend production và bản `.aab` cài qua thử nghiệm kín.
