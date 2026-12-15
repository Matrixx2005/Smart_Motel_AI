# Tin nhắn giữa chủ trọ và người thuê

## Cài đặt

Chạy toàn bộ `database/tenant_chat.sql` trong SQL Editor của project Supabase ứng dụng đang dùng, sau `tenant_accounts.sql`. File chạy trong transaction, có thể chạy lại. Gói cài mới trong `migration_manifest.json` đã bao gồm file này.

Chức năng sử dụng RPC PostgreSQL và phiên đăng nhập hiện có. Không thêm dependency Flutter hoặc Edge Function. Danh sách cuộc trò chuyện cập nhật mỗi 10 giây, nội dung cập nhật mỗi 6 giây khi trang chat đang hoạt động.

## Sử dụng

- Chủ trọ hoặc quản lý chọn nhà trọ, mở **Tin nhắn**, chọn phòng và gửi nội dung.
- Người thuê đã được cấp tài khoản đăng nhập, vào **Phòng của tôi → Nhắn tin với chủ trọ**.
- Một cuộc trò chuyện gắn với một ID hợp đồng. Những người thuê đang ở và được cấp quyền trong cùng hợp đồng cùng xem lịch sử.
- Hợp đồng mới tạo cuộc trò chuyện riêng kể cả khi dùng lại mã phòng. Chủ trọ và quản lý vẫn xem được lịch sử hợp đồng đã kết thúc. Người thuê mất quyền truy cập khi hợp đồng kết thúc, chuyển ra, bị thu hồi quyền hoặc nhà/phòng bị xóa mềm.
- Tin nhắn giới hạn 4.000 ký tự. Lượt gửi lỗi giữ bản nháp và mã gửi để thử lại. Máy chủ kiểm tra nội dung, người gửi và hợp đồng, chống tạo trùng khi gửi lại.
- Danh sách phía quản lý hiện số tin chưa đọc theo từng tài khoản. Trang chat đánh dấu đã đọc khi đang ở cuối cuộc trò chuyện.
- Nhân viên có vai trò `staff` không được truy cập chat.

## Kiểm tra

```powershell
flutter test --no-pub test/tenant_chat_widgets_test.dart test/workspace_ui_test.dart
cd test/sql
node --test tenant_chat.test.mjs full_install.test.mjs
```

Các kiểm thử dùng dữ liệu giả lập. Sau khi chạy SQL trên Supabase, dùng hai phiên trình duyệt đăng nhập bằng tài khoản chủ trọ và người thuê được cấp cùng hợp đồng, gửi tin hai chiều, kiểm tra đổi nhà trọ và thu hồi quyền.
