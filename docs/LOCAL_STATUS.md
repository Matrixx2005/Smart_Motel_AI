# Trạng thái bản local — 08/11/2026

## Đã thực hiện trong mã nguồn

- Giao diện dùng chung: bảng màu xanh, sidebar chia nhóm và cuộn được, chuyển
  nhà trọ, tìm chức năng Ctrl/Cmd K có hỗ trợ tiếng Việt không dấu, tiêu đề/nút
  thao tác responsive cho các trang nghiệp vụ.
- Dashboard có thẻ số liệu, biểu đồ doanh thu và tỷ lệ lấp đầy, lối tắt thao tác,
  yêu cầu mới, hợp đồng đến hạn và nhắc công nợ. Chỉ đọc dữ liệu từ provider.
- Phòng có thẻ/bảng chuyển đổi được, tìm kiếm/lọc, ảnh, sửa/xóa theo quyền.
- Đăng nhập chủ trọ/người thuê và đăng ký dùng cùng khung giao diện. Có màn hình
  hoàn tất đặt lại mật khẩu; xử lý link không còn phiên và đăng xuất sau đổi.
- Tách nợ cũ khỏi tổng tiền kỳ để tránh cộng trùng. Tạo hóa đơn trong transaction;
  thiếu giá/chỉ số hoặc chỉ số sai thì không để lại hóa đơn thiếu dòng.
- Kỳ áp dụng giá điện/nước được chọn rõ ràng; lưu cấu hình giá trong transaction.
- Tổng hợp doanh thu/công nợ ở PostgreSQL; đọc hóa đơn có phân trang để tránh
  thiếu dữ liệu do giới hạn số dòng API.
- Kiểm tra khoản thu/hoàn cọc ở database, khóa chống ghi đồng thời, mã chống
  ghi trùng khi thử lại và nhật ký thay đổi tiền. Bảo vệ chỉ số đã lập hóa đơn.
- Tạo nhà + thành viên, hợp đồng + người đại diện trong cùng transaction.
- Công cụ chạy local, kiểm tra/build, migration có ledger/checksum, backup DB và
  Storage, kiểm tra hash và khôi phục ảnh vào project phục hồi.
- Khởi tạo Git cục bộ; không tạo remote, không commit cấu hình client local.

## Đã xác minh

- 104 kiểm thử Flutter đạt, gồm kiểm tra nhập số, hợp đồng, yêu cầu/ảnh, đăng nhập,
  recovery, gửi lại giao dịch và responsive desktop/mobile.
- 58 kiểm thử Node/PostgreSQL PGlite/Edge Function mock đạt; có cài mới toàn bộ
  manifest, công nợ ba tháng, trên 1.000 hóa đơn, dữ liệu thiếu/sai, quyền truy cập,
  hoàn cọc, retry và checksum ảnh.
- Analyze không có error/warning; còn 6 info deprecated `dart:html` trong các
  adapter web, giữ SDK có sẵn theo yêu cầu không thêm dependency.
- Build Flutter Web release thành công.
- Trang, bootstrap, JavaScript và manifest được phục vụ tại localhost với HTTP 200.
- Ảnh giao diện tại `build/ui_review` đã được xem để rà bố cục. Đây là dữ liệu kiểm
  thử, không phải dữ liệu thực của người thuê. Các ảnh không nằm trong bản phát hành.

## Chưa thực hiện trên hệ thống thật

Không deploy website hoặc chạy migration lên Supabase trong phiên này. Bản local
vẫn kết nối Supabase được cấu hình, không phải bản offline. Cần triển khai SQL và
Edge Functions tương ứng để dùng những RPC mới với dữ liệu thật; xem RELEASE.md,
migration_manifest.json và TENANT_ACCOUNTS_SETUP.md. Với hệ thống đã đủ các script
tính năng/tenant_accounts, migration nâng cấp là `database/release_finance.sql`.

Nếu dữ liệu cũ đã thu nợ gộp trên hóa đơn mới vượt tiền kỳ, migration sẽ dừng để
đối soát; không tự chuyển/xóa tiền của người thuê. Chưa xác minh restore database,
Phone Auth/SMTP, push/SMS, concurrency trên Supabase thật hoặc nghiệm thu toàn bộ
luồng bằng tài khoản thực. Không coi kiểm thử mock/PGlite là đã nghiệm thu production.

## Mở lại ứng dụng

Chạy `run_local.bat` rồi mở địa chỉ localhost được in trong cửa sổ lệnh. Có thể
tiếp tục dùng `run_web.bat` cũ. Hướng dẫn nghiệp vụ nằm ở USER_GUIDE.md.
