# Nhắc nộp tiền phòng trong ứng dụng

1. Mở query mới trong Supabase SQL Editor của dự án, chạy toàn bộ `payment_reminders.sql`. File có transaction và chạy lại được.
2. Tải lại ứng dụng bằng Ctrl+F5.

Kiểm tra cài đặt:

```sql
select to_regprocedure('public.send_payment_reminder(uuid,text)') as gui_nhac,
       to_regprocedure('public.tenant_payment_reminders(uuid)') as nguoi_thue_xem;
```

Cách dùng: ở Tổng quan hoặc Phòng, bấm một khối phòng trên sơ đồ 3D. Bảng bên phải hiện tình trạng tiền phòng, số người ở, diện tích và tiền thuê. Với phòng còn nợ, chủ trọ hoặc quản lý bấm **Gửi nhắc nộp tiền** (có thể kèm lời nhắn). **Mở phòng** mở trang chi tiết: thông tin phòng, người thuê và hợp đồng, từng khoản chưa thanh toán (gửi nhắc cho từng hóa đơn) và yêu cầu hỗ trợ của phòng.

Người thuê đăng nhập sẽ thấy ngay hộp thoại "Bạn cần thanh toán hóa đơn" với số tiền, hạn, lời nhắn và thông tin chuyển khoản (cài ở mục thông tin thanh toán của nhà trọ). Thẻ nhắc nằm ở Trang chủ và Hóa đơn tới khi hóa đơn được thanh toán đủ. Ứng dụng kiểm tra nhắc mới mỗi phút khi đang mở.

Quy tắc: chỉ chủ trọ/quản lý gửi được; chỉ hóa đơn đã phát hành còn nợ; mỗi hóa đơn cách nhau ít nhất 10 phút; không gửi khi nhà trọ đang ẩn hóa đơn với người thuê. Chủ trọ thấy lần nhắc gần nhất và người thuê đã xem hay chưa. Đây là thông báo trong ứng dụng, không gửi SMS hay email.
