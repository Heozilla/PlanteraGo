# Nguồn dữ liệu

## 34 đơn vị hành chính cấp tỉnh (`backend/app/data/provinces.json`)

- **Văn bản gốc:** Quyết định 19/2025/QĐ-TTg ban hành Bảng danh mục và mã số các đơn vị hành chính Việt Nam, hiệu lực từ 01/07/2025, Phụ lục I (danh mục và mã số đơn vị hành chính cấp tỉnh).
- **Bản đã đối chiếu (2026-12-10):** danh sách 34 dòng (mã, tên) trích lại tại https://thuviennhadat.vn/phap-luat/danh-muc-va-ma-so-34-tinh-thanh-viet-nam-tu-01-7-2025-690649.html, khớp với các mã mẫu trong tin của Báo Sài Gòn Giải Phóng: https://www.sggp.org.vn/ban-hanh-bang-danh-muc-va-ma-so-cua-34-tinh-thanh-moi-post802486.html
- **Trường dữ liệu:** `code` = mã số 2 chữ số theo Phụ lục I; `name` = tên đầy đủ (kèm "Tỉnh"/"Thành phố"); `slug` = tên rút gọn không dấu, do PlanteraGo tự sinh (dùng làm khoá ổn định trong app, ví dụ để khớp với GeoJSON).
- Danh mục hành chính là văn bản quy phạm pháp luật, không thuộc đối tượng bảo hộ quyền tác giả (Luật SHTT, Điều 15), nên dùng được cho mục đích thương mại.
- **Cần làm trước khi phát hành:** đối chiếu một lần với bản PDF của Quyết định 19/2025/QĐ-TTg trên Công báo.

## GeoJSON ranh giới 34 tỉnh (Task 16)

Chưa chọn nguồn. Yêu cầu: giấy phép cho phép dùng thương mại, đúng 34 đơn vị sau 01/07/2025; ghi rõ nguồn, giấy phép và cách giản lược ở đây.
