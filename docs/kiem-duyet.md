# Xử lý báo cáo PlanteraGo 1.0.11

## Trước khi mở kênh công khai

- Chỉ định người trực, người thay thế và người xử lý đề nghị xem xét lại. Kiểm tra hàng đợi và hộp thư ghi ở [điều khoản](../web/terms.html) hằng ngày. Ưu tiên nguy cơ đối với trẻ em, đe doạ và lộ thông tin riêng tư. Thống nhất cách chuyển sự việc khẩn cấp cho người có trách nhiệm.
- Kiểm tra migration `0017` trên môi trường thử nghiệm. Workflow `migrate.yml` chạy trên `main` khi đường dẫn migration thay đổi. Kiểm tra kết quả trước khi cho ứng dụng dùng API mới. Lên lịch cập nhật cho người dùng 1.0.10 vì bản cũ không có bước đồng ý điều khoản.
- Công cụ chỉ chạy từ thư mục `backend` trên máy quản trị có cấu hình riêng. Không có API quản trị công khai. Chỉ cấp quyền truy cập cơ sở dữ liệu và kho tệp cho người được uỷ quyền. Giữ bí mật ngoài Git và ngoài lịch sử lệnh. Xác minh đúng môi trường, cơ sở dữ liệu và kho ảnh trước khi chạy. Khi xử lý kho thật phải dùng `APP_ENV=prod` và `STORAGE_PROVIDER=r2`.
- Chạy `cleanup` hằng ngày bằng lịch vận hành riêng và theo dõi mã thoát. Lệnh này dọn ảnh bỏ dở, thử xoá lại ảnh và dọn báo cáo đã đóng quá 30 ngày. Repo chưa kích hoạt lịch trên máy chủ của bạn.
- Kiểm tra hộp thư ghi trên [trang xoá từng loại dữ liệu](../web/delete-data.html). Xác minh người yêu cầu và phạm vi dữ liệu trước khi xử lý. Nếu họ muốn giữ tài khoản, chỉ xử lý các mục được yêu cầu. Không yêu cầu mật khẩu hoặc mã đăng nhập qua email.

## Ảnh tải lên nhưng chưa lưu

Khi cấp URL tải ảnh, API ghi khoá vào `pending_media_uploads`. URL cho phép tải trong 10 phút. Người dùng có 24 giờ kể từ lúc cấp URL để lưu hoặc thử lại. Khi lưu thành công, API bỏ khoá chờ trong cùng giao dịch. Xoá tài khoản vẫn giữ các công việc dọn ảnh chưa gắn với bản ghi.

Lần chạy `cleanup` đầu tiên sau hạn trên chuyển ảnh bỏ dở sang `pending_media_deletes` và kiểm tra lại các tham chiếu trước khi xoá. Ảnh đang được lưu sẽ được bỏ qua trong lượt đó. Nếu kho ảnh lỗi, chạy lại lệnh sau khi khôi phục kết nối. Cơ chế này chỉ theo dõi URL được cấp từ khi triển khai API mới. Không hạ migration `0017` khi còn ảnh chờ vì thao tác đó xoá bảng theo dõi.

## Xử lý từng trường hợp

Trong thư mục `backend`, dùng Python của môi trường dự án. Thay `REPORT_UUID` bằng mã trong hàng đợi. Chỉ chạy lệnh quyết định phù hợp sau khi kiểm tra.

```powershell
uv run python -m app.modules.safety.moderate list
uv run python -m app.modules.safety.moderate review REPORT_UUID
```

`list` liệt kê mã, trạng thái, loại, lý do và thời điểm. `review` chuyển từ `pending` sang `reviewing` và đọc nội dung hiện còn khớp với báo cáo. Không chuyển tiếp kết quả ra ngoài nhóm phụ trách. Chỉ số ảnh bắt đầu từ 0. Dùng công cụ nội bộ được cấp quyền nếu cần xác minh tệp. Không tải xuống, nhân bản hay gửi lại tài liệu xâm hại trẻ em.

| Lệnh sau `moderate` | Tác dụng |
|---|---|
| `dismiss REPORT_UUID --note "Lý do"` | Bác bỏ hoặc đóng trường hợp không còn đủ căn cứ. |
| `remove REPORT_UUID --note "Lý do"` | Gỡ nội dung theo phạm vi bên dưới. |
| `restrict REPORT_UUID --note "Lý do"` | Hạn chế chia sẻ của thành viên hoặc tác giả bài nhật ký đã xác minh. Vẫn cho đọc, báo cáo và xoá tài khoản. |
| `remove-restrict REPORT_UUID --note "Lý do"` | Gỡ và hạn chế khi cả hai biện pháp đều phù hợp. |
| `restore USER_UUID` | Gỡ hạn chế sau xem xét lại. Dùng mã tài khoản, không dùng mã báo cáo. |
| `cleanup` | Dọn báo cáo hết thời gian lưu và thử lại việc xoá ảnh, bỏ qua tệp còn tham chiếu. |

- Kiểm tra quyền sở hữu, bối cảnh và đối tượng trước khi quyết định. Ghi lý do ngắn gọn, không ghi thông tin riêng tư trong lệnh. Máy chủ không cho gỡ theo báo cáo cũ khi nội dung đã đổi hoặc biến mất. Khi đó xác minh lại, đề nghị báo cáo mới nếu cần và đóng báo cáo cũ có ghi lý do.
- Báo cáo ảnh chỉ gỡ ảnh đã chọn. Bài không còn chữ hoặc ảnh sẽ bị gỡ. Gỡ bài sẽ gỡ cả ảnh của bài. Gỡ hồ sơ đặt lại tên và ảnh đại diện. Gỡ lời mời thu hồi cả mã và liên kết đó. Gỡ thông tin chuyến đặt lại tên, bìa và điểm đến. Gỡ mục lịch trình thay tiêu đề và bỏ ghi chú, ghim. Đồ cần mang và khoản chi chỉ đổi tiêu đề, giữ nguyên số tiền. Kiểm tra kỹ trước khi gỡ vì thao tác không hoàn tác bằng `restore`.
- Chỉ hạn chế qua báo cáo hồ sơ hoặc nhật ký. Chủ chuyến hoặc người tạo mục chung có thể khác người sửa cuối. Nếu người dùng khiếu nại, kiểm tra mã tài khoản và căn cứ trong hệ thống nội bộ trước khi gỡ hạn chế. Tuyệt đối không tiết lộ danh tính người gửi.
- Khi kho tệp gặp lỗi hoặc tiến trình bị ngắt sau khi lưu thay đổi, kiểm tra hàng đợi `pending_media_deletes` và chạy `cleanup`. Hàng đợi dùng chung cho kiểm duyệt, thay ảnh, xoá nhật ký và xoá tài khoản. Lệnh kiểm tra lại các tham chiếu trước khi xoá tệp. Nếu lệnh báo lỗi, kiểm tra kết nối và quyền của kho ảnh rồi chạy lại. Kiểm tra lại bằng tài khoản khác sau đồng bộ. Ảnh đã lưu trên máy ngoại tuyến và tệp PDF đã chia sẻ có thể còn tồn tại.

## Kiểm thử trước khi gửi bản

Dùng dữ liệu mẫu vô hại. Tài khoản A tạo chuyến và bài có hai ảnh. Tài khoản B xem trước lời mời, tham gia với quyền xem rồi báo cáo ảnh thứ hai và chủ chuyến. Kiểm tra không có thông tin người gửi trong giao diện A. Thử xử lý một ảnh, bác bỏ báo cáo còn lại, kiểm tra ảnh đầu tiên và nội dung bài vẫn nguyên vẹn sau mở lại. Thử chặn, bỏ chặn, cấm và bỏ cấm qua mã phòng, QR và liên kết. Kiểm tra quỹ, lịch trình và tài khoản bị hạn chế.

Hướng dẫn ngắn cho người duyệt trong mục quyền truy cập, sau khi chuẩn bị tài khoản thử có dữ liệu mẫu và xác minh đăng nhập được từ bên ngoài Việt Nam.

> Sign in with the supplied email and password. Review and accept the terms if prompted. Open the sample trip. Tap the flag to report shared content. In “Nhật ký”, open the post menu or tap a photo and use the flag. In “Nhóm”, open a member’s menu to report or block them. Manage blocked users under “Tôi” → “Người đã chặn”.

Tham khảo [chính sách nội dung do người dùng tạo](https://support.google.com/googleplay/android-developer/answer/9876937?hl=vi) và [bảng kiểm phát hành](play-release.md).
