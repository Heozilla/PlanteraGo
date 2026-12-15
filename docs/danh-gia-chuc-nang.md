# Đánh giá 13 chức năng mục tiêu của PlanteraGo (15/12/2026)

Đánh giá dựa trên code thực tế ở nhánh `main` (app Flutter trong `lib/`, backend FastAPI trong `backend/app/`).

## 1. Đã có và chưa có

| # | Chức năng | Trạng thái | Căn cứ trong code |
|---|---|---|---|
| 1 | Tìm địa điểm, quán ăn nổi bật, gắn toạ độ lên bản đồ | **Có, một phần** | `places/` (VIETMAP autocomplete + tìm theo loại: Tham quan, Quán ăn, Cà phê, Lưu trú), ghim tay trên bản đồ (`place_search_sheet.dart`). **VIETMAP không có đánh giá sao hay ảnh** (`vietmap.py`), nên app chưa biết quán nào "nổi bật". |
| 2 | Tuyến đường giữa các điểm trong ngày | **Có** | `routes/` (VIETMAP Route v4, xe máy/ô tô/đi bộ, cache 24 giờ, tối đa 25 điểm), dòng "x phút · y km" giữa các mục, tab Bản đồ lọc theo ngày. |
| 3 | AI gợi ý lịch trình | Chưa | Không có thư viện hay API AI nào. |
| 4 | Danh sách đồ cần mang chung | Chưa | Không có bảng hay màn hình nào. |
| 5 | Lưu vé, mã đặt phòng cho cả nhóm | Chưa | Chỉ có ô ghi chú chữ trong từng mục. |
| 6 | Quỹ chung, ghi chi tiêu | **Một phần** | Có "Chi phí dự kiến" cho từng mục (`est_cost_vnd`), nhưng **không cộng tổng**, không có chi tiêu thực tế, không có quỹ. |
| 7 | Chia tiền cuối chuyến | Chưa | |
| 8 | Bình chọn trong nhóm | Chưa | |
| 9 | Nhật ký ảnh và ghi chú theo địa điểm | Chưa | Chỉ có ảnh bìa chuyến đi và ảnh đại diện. |
| 10 | Xuất PDF xem khi mất sóng | **Chưa PDF, nhưng đã có xem offline** | `trip_cache.dart` lưu 5 chuyến mở gần nhất, mở được khi mất mạng (chỉ xem). Bản đồ nền không lưu offline. |
| 11 | Chia sẻ lịch trình lên cộng đồng | Chưa | Mọi chuyến đi đều riêng tư theo nhóm. |
| 12 | Clone lịch trình mẫu | Chưa | |
| 13 | Thông báo đẩy nhắc giờ | Chưa | Không có Firebase hay thư viện thông báo. |

**Đã có: 2 chức năng đầy đủ (1, 2) và 2 phần nền (6, 10).** Ngoài 13 chức năng này, app còn có: tài khoản (email + Google), mời nhóm bằng link/mã phòng với quyền Chỉnh sửa/Chỉ xem, đồng bộ lịch trình giữa các máy (15 giây/lần), xử lý xung đột khi hai người cùng sửa, cảnh báo giờ trùng nhau, bản đồ tỉnh thành đã đến.

## 2. Chức năng đã có: cần cải thiện gì

### Tìm địa điểm (#1)
- **Nghiệp vụ:** "nổi bật" chưa đúng nghĩa vì VIETMAP không có đánh giá. **Không nên hứa "nổi bật"** trong mô tả; nói "tìm địa điểm, quán ăn".
- **Hiệu năng/chi phí:** mỗi người tối đa 300 lượt tìm/ngày (`quota_places_per_day`), có cache. Ổn.
- **UX:** khi chọn địa điểm mà tiêu đề còn trống, app đã tự điền tên địa điểm (đã kiểm tra lại code).

### Lịch trình (nền của mọi chức năng)
- **Giờ mặc định của mục mới luôn là 08:00** (`item_form_sheet.dart:107`). Nên lấy **giờ kết thúc (hoặc giờ bắt đầu + 1 giờ) của mục cuối cùng trong ngày**.
- **Không có tổng chi phí** theo ngày và cả chuyến, dù đã có dữ liệu. Thêm một dòng "Dự kiến: 1.250.000 đ" ở đầu mỗi ngày là việc nhỏ, giá trị cao.
- Đóng bảng chọn tỉnh xong, con trỏ tự nhảy về ô tên chuyến đi và bật bàn phím (lỗi nhỏ đã thấy khi thử).
- Đồng bộ 15 giây/lần chỉ khi đang mở chuyến: ổn với số người dùng hiện tại.

### Tuyến đường (#2)
- **Đi bộ dùng quãng đường xe máy**, chỉ đổi tốc độ (`vietmap.py`, VIETMAP không có chế độ đi bộ). Nên ghi chú "ước tính" khi chọn đi bộ.
- Mục không gắn địa điểm bị bỏ qua khi vẽ tuyến; nên có gợi ý nhỏ "2 mục chưa có địa điểm".

### Xem offline (#10)
- Chỉ lưu **5 chuyến mở gần nhất**, và người dùng **không biết** chuyến nào đã được lưu. Nên có nút **"Lưu để xem offline"** hoặc nhãn "Đã lưu offline".

## 3. Chức năng nào đáng làm, chức năng nào nên đơn giản hoá

| # | Đánh giá | Đề xuất MVP |
|---|---|---|
| 4 Đồ cần mang | Giá trị cao, rất dễ dùng | Danh sách chung của chuyến: thêm món, tick "đã mang", hiện ai đã tick. Không cần phân loại hay mẫu. |
| 6 + 7 Chi tiêu + chia tiền | **Giá trị cao nhất** với đi nhóm | Gộp thành một tab **"Chi tiêu"**: ghi khoản chi (ai trả, bao nhiêu, chia đều cho những ai) → app tự tính **"A trả B bao nhiêu"**. **Bỏ "quỹ chung"** ở bản đầu: quỹ chung chỉ là một người trả trước, đã có sẵn trong mô hình "ai trả". |
| 13 Nhắc giờ | Hữu ích khi đang đi | **Không dùng push từ máy chủ** (phải cài Firebase, cập nhật An toàn dữ liệu). Dùng **thông báo cục bộ trên máy**: bật "Nhắc tôi" thì máy tự nhắc 15 phút trước mỗi mục. Không cần máy chủ. |
| 10 Xuất PDF | Giá trị trung bình, vì app đã xem offline được | Làm **"Chia sẻ lịch trình"** ra chữ (gửi Zalo) và PDF bằng thư viện in. Thêm nút "Lưu offline". |
| 5 Vé, mã đặt phòng | **Đã bỏ (15/12).** Hữu ích nhưng **dữ liệu nhạy cảm** | Ảnh hiện lưu ở bucket công khai (`media/storage.py`, `public_url`): **không được dùng chỗ này cho vé**. Cần lưu riêng tư + đường dẫn tạm có hạn. MVP: mục "Giấy tờ" chỉ thành viên xem được. |
| 9 Nhật ký | Có giá trị cảm xúc, khác hẳn lịch trình (kế hoạch ≠ kỷ niệm) | Tab **"Nhật ký"** riêng: mỗi bài = vài ảnh + đoạn viết + ngày, **có thể gắn với một điểm đã đi** (chọn từ lịch trình) để hiện trên bản đồ. Cả nhóm cùng đăng, xem theo dòng thời gian từng ngày. |
| 8 Bình chọn | Rườm rà nếu làm riêng | MVP: thêm mục lịch trình dạng **"Đề xuất"**, thành viên bấm 👍, chủ chuyến chốt. Không cần màn hình poll riêng. |
| 3 AI gợi ý | Ấn tượng khi demo, nhưng tốn tiền API, có thể bịa địa điểm | Làm sau cùng. AI chỉ gợi ý tên, rồi app **tra lại từng địa điểm bằng VIETMAP** trước khi thêm, người dùng duyệt từng mục. Phải cập nhật chính sách quyền riêng tư (gửi dữ liệu cho nhà cung cấp AI). |
| 12 Clone | Hữu ích nếu tách khỏi cộng đồng | MVP: **"Nhân bản chuyến đi"** (sao chép chuyến của mình hoặc từ một link chia sẻ). |
| 11 Cộng đồng | **Đã bỏ (15/12).** Không thực tế lúc này | Nội dung công khai do người dùng tạo bắt buộc phải có **báo cáo + chặn + kiểm duyệt** theo chính sách Google Play, và phải khai lại bảng phân loại nội dung. Đề xuất **bỏ hoặc để sau khi app đã lên chính thức**. |

## 4. Thứ tự làm (mỗi chức năng khoảng 2 ngày)

Nguyên tắc: làm cái **giá trị cao, ít rủi ro, dùng lại kiến trúc sẵn có** trước (bảng mới gắn với chuyến đi + quyền thành viên + đồng bộ kiểu `/changes`). Để sau những cái cần hạ tầng mới (AI, lưu trữ riêng tư, nội dung công khai).

| Đợt | Ngày | Nội dung | Vì sao trước |
|---|---|---|---|
| 0 | 16–17/12 | **Hoàn thiện cái đã có:** tổng chi phí theo ngày/chuyến, giờ mặc định thông minh, tự điền tiêu đề từ địa điểm, nút "Lưu offline", sửa lỗi con trỏ nhảy | Người thử đang dùng: sửa trải nghiệm có giá trị ngay, ít rủi ro |
| 1 | 18–19/12 | **#4 Đồ cần mang** | Dễ nhất, dựng khuôn cho "bảng mới gắn chuyến đi" |
| 2 | 20–21/12 | **#6 Ghi chi tiêu** (ai trả, bao nhiêu, chia cho ai) | Giá trị cao nhất, dùng lại khuôn ở đợt 1 |
| 3 | 22–23/12 | **#7 Chia tiền** (tính "ai trả ai") | Nối tiếp đợt 2 |
| 4 | 24–25/12 | **#13 Nhắc giờ** (thông báo cục bộ) | Không cần máy chủ |
| 5 | 26–27/12 | **#10 Chia sẻ/PDF lịch trình** | Thư viện sẵn có, độc lập |
| — | ~28/12 | **Nộp đơn phát hành chính thức** | Đủ 14 ngày thử nghiệm; tạm dừng tính năng lớn, chỉ sửa lỗi |
| 6 | sau khi lên chính thức | #9 Nhật ký (tab riêng, 2 đợt: đăng bài + gắn lên bản đồ) | Dùng lại hệ thống tải ảnh sẵn có |
| 7 | | #8 Đề xuất + 👍 | |
| 9 | | #12 Nhân bản chuyến đi | |
| 10 | để sau cùng | #3 AI gợi ý | Tốn chi phí, cần cập nhật chính sách |

**Lưu ý khi cập nhật trong lúc thử nghiệm kín:**
- Mỗi bản tải lên phải **tăng `versionCode`**.
- Chức năng nào thu thập loại dữ liệu mới (ảnh vé, gửi dữ liệu cho AI…) thì phải **cập nhật mục An toàn dữ liệu** và trang chính sách quyền riêng tư **trước** khi phát hành.
- Ưu tiên ổn định trong 1 tuần trước khi nộp đơn phát hành chính thức.

## 5. Lộ trình rút gọn (chốt 15/12: còn hỗ trợ tới thứ 7 19/12, bỏ AI)

| Ngày | Việc | Bản |
|---|---|---|
| Thứ 3 15/12 (tối) – Thứ 4 16/12 | Hoàn thiện phần đã có + #4 Đồ cần mang | 1.0.3 |
| Thứ 5 17/12 | #6 + #7 Chi tiêu và chia tiền | 1.0.4 |
| Thứ 6 18/12 | #13 Nhắc giờ (thông báo cục bộ) + #10 Chia sẻ lịch trình/PDF | 1.0.5 |
| Thứ 7 19/12 | Sửa lỗi người thử báo; soạn sẵn câu trả lời đơn phát hành chính thức; hướng dẫn tự build và tải lên | — |
| ~28/12 (tự làm) | Nộp đơn phát hành chính thức theo bản soạn sẵn | — |
| Sau đó (tuỳ chọn) | #9 Nhật ký, #8 Đề xuất + 👍, #12 Nhân bản chuyến đi | — |

Đã bỏ: #3 AI, #5 Vé và mã đặt phòng, #11 Cộng đồng.
