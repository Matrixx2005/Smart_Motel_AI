# Thông báo trong ứng dụng

1. Nếu chưa cài bản nâng cấp portal/chat/biên lai trước đó, chạy toàn bộ `upgrade_portal_messaging.sql` trước.
2. Mở query mới trong Supabase SQL Editor của dự án ứng dụng đang dùng, chạy toàn bộ `in_app_notifications.sql`. File có transaction, có thể chạy lại và giữ trạng thái đã đọc.
3. Tải lại ứng dụng bằng Ctrl+F5. Chủ trọ thấy chuông trên thanh công cụ của nhà trọ đang chọn. Người thuê thấy chuông khi đã chọn hợp đồng.

Kiểm tra cài đặt:

```sql
select to_regprocedure('public.app_notifications(uuid,uuid)') as tai_thong_bao,
       to_regprocedure('public.app_notifications_mark_read(uuid,uuid,text)') as danh_dau_da_doc;
```

Cả hai cột cần trả về tên hàm. Nếu báo `MISSING_PREREQUISITE`, chạy bản nâng cấp ở bước 1 trước; không xóa bảng hay chạy lại bộ cài mới.

Thông báo phản ánh dữ liệu hiện tại. Hóa đơn nháp/hủy bị ẩn; chủ trọ thấy công nợ quá hạn, biên lai chờ duyệt, yêu cầu mới, phản hồi hỗ trợ, tin nhắn chưa đọc và hợp đồng còn tối đa 30 ngày hoặc đã hết hạn. Người thuê thấy hóa đơn, kết quả đối soát biên lai do mình gửi, phản hồi hỗ trợ, tin nhắn và thời hạn hợp đồng. Các mục công việc có thể biến mất sau khi xử lý, gia hạn hoặc thu hồi quyền; đây không phải nhật ký kiểm toán.

Mỗi tài khoản lưu trạng thái đã đọc riêng trên máy chủ. Thông báo cập nhật khoảng 15 giây một lần khi ứng dụng đang mở; có bộ lọc Tất cả/Chưa đọc, đánh dấu từng mục hoặc tất cả. Hiển thị tối đa 100 mục hiện tại và ưu tiên mục chưa đọc. Tin nhắn vẫn có trạng thái đọc chat riêng.

Thử bằng hai phiên đăng nhập: người thuê gửi biên lai/tin nhắn/yêu cầu; chủ trọ kiểm tra chuông, mở đúng mục, duyệt hoặc từ chối biên lai; người thuê kiểm tra thông báo kết quả và lý do. Đánh dấu một mục đã đọc rồi tải lại trang để kiểm tra vẫn giữ trạng thái. Đổi nhà trọ/hợp đồng và thu hồi quyền để kiểm tra phạm vi dữ liệu. Kiểm thử tự động dùng PostgreSQL cục bộ và dữ liệu giả lập, không thay thế bước thử trên Supabase thật.
