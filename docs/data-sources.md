# Nguồn dữ liệu

## 34 đơn vị hành chính cấp tỉnh (`backend/app/data/provinces.json`)

- **Văn bản gốc:** Quyết định 19/2025/QĐ-TTg ban hành Bảng danh mục và mã số các đơn vị hành chính Việt Nam, hiệu lực từ 01/07/2025, Phụ lục I (danh mục và mã số đơn vị hành chính cấp tỉnh).
- **Bản đã đối chiếu (2026-12-10):** danh sách 34 dòng (mã, tên) trích lại tại https://thuviennhadat.vn/phap-luat/danh-muc-va-ma-so-34-tinh-thanh-viet-nam-tu-01-7-2025-690649.html, khớp với các mã mẫu trong tin của Báo Sài Gòn Giải Phóng: https://www.sggp.org.vn/ban-hanh-bang-danh-muc-va-ma-so-cua-34-tinh-thanh-moi-post802486.html
- **Trường dữ liệu:** `code` = mã số 2 chữ số theo Phụ lục I; `name` = tên đầy đủ (kèm "Tỉnh"/"Thành phố"); `slug` = tên rút gọn không dấu, do PlanteraGo tự sinh (dùng làm khoá ổn định trong app, ví dụ để khớp với GeoJSON).
- Danh mục hành chính là văn bản quy phạm pháp luật, không thuộc đối tượng bảo hộ quyền tác giả (Luật SHTT, Điều 15), nên dùng được cho mục đích thương mại.
- **Cần làm trước khi phát hành:** đối chiếu một lần với bản PDF của Quyết định 19/2025/QĐ-TTg trên Công báo.

## GeoJSON ranh giới 34 tỉnh (`assets/geo/vn_provinces_34.json`)

- **Nguồn:** geoBoundaries, bộ gbOpen, Việt Nam cấp ADM1 (63 tỉnh/thành cũ, cập nhật 19/01/2023): https://www.geoboundaries.org/api/current/gbOpen/VNM/ADM1/ — tệp `geoBoundaries-VNM-ADM1.geojson`.
- **Giấy phép:** geoBoundaries ghi `boundaryLicense = Public Domain` cho bộ này (nguồn gốc: Wikimedia Commons), nên dùng được cho mục đích thương mại, không bắt buộc ghi công. PlanteraGo vẫn ghi nguồn ở đây.
- **Cách tạo 34 tỉnh:** Nghị quyết 202/2025/QH15 sáp nhập **nguyên vẹn** các tỉnh cũ (không chia tách), nên mỗi tỉnh mới là hợp (union) các tỉnh cũ tương ứng. Bảng ghép và script nằm ở `tool/build_province_geojson.py`; chạy lại bằng
  `uv run --with shapely python tool/build_province_geojson.py <geoBoundaries-VNM-ADM1.geojson>`.
- **Giản lược:** shapely `simplify` sai số 0,006° (~650 m, không thấy được trên màn hình điện thoại), bỏ các mảnh đảo ven bờ nhỏ hơn 0,0004 độ², bỏ lỗ bên trong, toạ độ làm tròn 4 chữ số. Kết quả ~73 KB, 3.734 điểm.
- **Hoàng Sa và Trường Sa:** dữ liệu nguồn đã có hai quần đảo, thuộc Đà Nẵng và Khánh Hòa. Script giữ nguyên mọi đảo ở phía đông kinh độ 110°; app vẽ thêm vòng tròn và nhãn "QĐ. Hoàng Sa", "QĐ. Trường Sa" để nhìn thấy và chạm được.
- **Cần làm trước khi phát hành:** xem lại bản đồ trong app cùng người am hiểu quy định về bản đồ ở Việt Nam (thể hiện chủ quyền, đường biên). Ranh giới ở đây là ranh giới hành chính giản lược, chỉ để minh hoạ "đã đến tỉnh nào".
