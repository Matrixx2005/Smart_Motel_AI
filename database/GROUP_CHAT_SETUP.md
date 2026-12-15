# Nhóm chung và chat riêng từng phòng

## Cài đặt

1. Đã chạy `tenant_chat.sql` (chat riêng từng phòng) và `in_app_notifications.sql`.
2. Chạy toàn bộ `database/group_chat.sql` trong SQL Editor của Supabase. File chạy
   trong transaction và có thể chạy lại (bản cập nhật thêm RPC `group_chat_rename`).

Thứ tự đầy đủ nằm trong `migration_manifest.json`. Không cần thêm Edge Function hay
dependency Flutter.

## Sử dụng

**Chủ trọ / quản lý** — mục **Tin nhắn**:

- Tab **Chat từng phòng**: mỗi hợp đồng có một cuộc trò chuyện riêng giữa chủ trọ,
  quản lý và những người thuê được cấp quyền trong hợp đồng đó.
- Tab **Nhóm chung**: bấm **Tạo nhóm chung**, đặt tên (1–80 ký tự). Mọi người thuê
  đang được cấp quyền trong nhà trọ tự động là thành viên, kể cả người vào sau (xem
  được lịch sử nhóm).
- Nút ⚙ trên từng nhóm: **Đổi tên nhóm**, **Lưu trữ nhóm** (giữ lịch sử, dừng gửi tin)
  hoặc **Mở lại nhóm**. Tối đa 20 nhóm đang hoạt động mỗi nhà trọ, tên không trùng.
- Số tin chưa đọc hiện trên từng tab, từng nhóm/phòng và trên sidebar.

**Người thuê** — **Phòng của tôi → Trao đổi với chủ trọ**: chọn **Chat riêng phòng tôi**
hoặc **Nhóm chung**. Tin nhắn trong nhóm hiện tên kèm số phòng (ví dụ "Bình · Phòng 101").

## Quyền

- Nhân viên `staff`, người ngoài nhà trọ và tài khoản chưa đăng nhập không truy cập được.
- Người thuê mất quyền xem nhóm khi hợp đồng kết thúc, chuyển ra hoặc bị thu hồi quyền.
- Chỉ chủ trọ/quản lý được tạo, đổi tên, lưu trữ nhóm.
- Gửi lại cùng mã gửi không tạo tin trùng; giới hạn 30 tin/phút mỗi người.

## Kiểm tra

```powershell
flutter test --no-pub test/group_chat_widgets_test.dart test/tenant_chat_widgets_test.dart
cd test/sql
node --test group_chat.test.mjs tenant_chat.test.mjs full_install.test.mjs
```

Sau khi chạy SQL trên Supabase, mở hai phiên trình duyệt (chủ trọ và hai người thuê ở
hai phòng khác nhau), tạo nhóm, gửi tin qua lại, thử lưu trữ/mở lại và thu hồi quyền.
