# Cổng người thuê v3

Thêm vào cổng người thuê và trang chủ trọ: thông tin chuyển khoản kèm mã QR trên hóa đơn,
tải ảnh/in hóa đơn và hợp đồng, thông báo tự tính (hóa đơn mới, sắp/quá hạn, hợp đồng sắp hết hạn),
yêu cầu gia hạn, biểu đồ điện nước, thông tin phòng/bàn giao, chia đều theo số người ở
và trao đổi qua lại trong từng yêu cầu.

## Triển khai

1. Chạy [tenant_portal_v3.sql](tenant_portal_v3.sql) trong Supabase SQL Editor **sau** `property_contract_fix.sql`
   (đã có trong `migration_manifest.json`). File chạy trong một transaction và có thể chạy lại.
2. Chạy lại [verify_release.sql](verify_release.sql); kết quả đúng là `DATABASE_CHECKS_PASSED`.
3. Không cần deploy Edge Function mới. Cần build lại bản web.

File chỉ **thêm** bảng và hàm mới (`property_payment_info`, `contract_renewal_requests`,
`tenant_request_messages`, `tenant_portal_extras`, ...), không sửa bảng hay hàm cũ. Các bảng mới đóng
truy cập trực tiếp; chỉ dùng qua hàm RPC có kiểm tra quyền.

## Chủ trọ

- **Thông tin thanh toán & mã QR:** trang **Nhà trọ** → biểu tượng QR. Nhập ngân hàng, số tài khoản,
  chủ tài khoản, nội dung chuyển khoản (`{room}` = mã phòng, `{period}` = kỳ hóa đơn) và tải ảnh QR
  (PNG/JPG/WebP, tối đa khoảng 300 KB, lưu trực tiếp trong cơ sở dữ liệu). Thông tin hiện trên hóa đơn
  người thuê và khi in hóa đơn ở trang Hóa đơn. Tắt "Hiện hóa đơn" ở cài đặt cổng thì thông tin này cũng ẩn.
- **Yêu cầu gia hạn:** thẻ hợp đồng hiện khung vàng khi người thuê xin gia hạn. **Duyệt và gia hạn** mở
  hộp thoại gia hạn như thường; gia hạn xong yêu cầu được đánh dấu đã duyệt. **Từ chối** kèm lý do.
- **Trao đổi:** trang **Yêu cầu người thuê** → **Trao đổi với người thuê**. Nhân viên chỉ xem.

## Người thuê

- Mỗi hóa đơn có nút **Xem · In · Tải ảnh** (PNG) và **In / Lưu PDF**; hợp đồng có **In / Lưu PDF hợp đồng**
  (dùng mẫu của chủ trọ và chữ ký đã có).
- Thông báo, biểu đồ điện nước, thông tin phòng và chia đều theo số người đang ở được tính tại thời điểm xem.
  Phần chia đều chỉ để tham khảo: chủ trọ vẫn lập và thu một hóa đơn cho cả phòng.

## Chưa có

- Thông báo đẩy tự động khi có hóa đơn mới hoặc sắp hết hạn: hiện chỉ có nhắc nợ thủ công; thông báo mới
  hiện trong cổng khi người thuê mở trang.
