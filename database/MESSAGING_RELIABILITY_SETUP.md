# Cập nhật gửi tin và số tin chưa đọc

## Chạy SQL

Trong SQL Editor của project Supabase `zkozgvxndciwdsoblqbk`, mở query mới và chạy toàn bộ `database/upgrade_portal_messaging.sql`.

Bản kiểm tra API hiện tại chưa tìm thấy hàm đọc trao đổi hỗ trợ và biên lai. Vì vậy bản cập nhật gộp cả `tenant_portal_v3.sql`, `invoice_transfer_receipts.sql`, `tenant_chat.sql` và `messaging_reliability.sql` theo đúng thứ tự. Không cần chạy từng file này thêm lần nữa.

File gộp kiểm tra các bảng và hàm nền trước khi thay đổi, chạy trong một transaction và có thể chạy lại. Nếu báo `MISSING_PREREQUISITE`, gửi lại nguyên thông báo để xác định migration nền còn thiếu. Không chạy lại bộ cài mới hay xóa bảng tài khoản. Khi có lỗi, transaction không áp dụng một phần bản nâng cấp.

Nếu một môi trường khác đã cài đầy đủ portal v3, biên lai và chat, có thể chỉ chạy `database/messaging_reliability.sql` tại môi trường đó. Nội dung bổ sung gồm cột mã gửi cho phản hồi hỗ trợ, chỉ mục chống trùng, hàm gửi có mã cố định và hàm đếm tin chưa đọc theo tài khoản.

Kiểm tra sau khi chạy:

```sql
select
  to_regprocedure('public.tenant_request_post_message_once(uuid,text,uuid)') as gui_ho_tro,
  to_regprocedure('public.tenant_chat_unread(uuid,uuid)') as dem_tin_chua_doc,
  to_regprocedure('public.tenant_request_thread(uuid)') as trao_doi_ho_tro,
  to_regprocedure('public.invoice_receipts(uuid,boolean,uuid)') as bien_lai;
```

Cả bốn cột cần trả về tên hàm. Sau đó tải lại ứng dụng bằng Ctrl+F5.

## Hành vi

- Một lượt gửi phản hồi hỗ trợ giữ cùng mã khi thử lại sau lỗi mạng. Máy chủ trả lại tin đã lưu nếu nội dung và yêu cầu khớp. Sửa nội dung tạo lượt gửi mới.
- Chủ trọ thấy tổng tin chưa đọc ở menu Tin nhắn của nhà trọ đang chọn, kể cả khi thu gọn menu. Mỗi phòng vẫn có bộ đếm trong danh sách.
- Người thuê thấy số tin chưa đọc trên mục Tin nhắn của hợp đồng đang chọn, trên cả menu máy tính và thanh điều hướng điện thoại.
- Bộ đếm tự cập nhật mỗi 6 giây. Mở chat ở cuối danh sách đánh dấu đã đọc và cập nhật bộ đếm. Mục chat đang ẩn không đánh dấu đã đọc.
- Bộ đếm thuộc từng tài khoản. Một người đọc không xóa trạng thái chưa đọc của người khác. Thu hồi quyền chặn lượt đọc/gửi và gọi bộ đếm tiếp theo.

## Kiểm tra với hai tài khoản sau khi cài

1. Dùng hai phiên trình duyệt riêng, đăng nhập chủ trọ và người thuê được cấp quyền cùng một hợp đồng thử.
2. Chủ trọ gửi tin, người thuê ở Trang chủ chờ tối đa 6 giây để thấy số tin trên mục Tin nhắn. Mở chat rồi kiểm tra số tin giảm. Gửi theo chiều ngược lại và kiểm tra menu của chủ trọ.
3. Trong trao đổi của một yêu cầu hỗ trợ, thử gửi khi mất mạng và gửi lại sau khi kết nối phục hồi. Kiểm tra chỉ có một bản tin và bản nháp được giữ khi thất bại.
4. Thu hồi quyền người thuê trong hợp đồng thử, kiểm tra lượt gửi/đọc tiếp theo bị chặn. Cấp lại quyền và thử đăng nhập lại.
5. Với hóa đơn thử, người thuê tải ảnh biên lai. Trước khi chủ trọ xác nhận, kiểm tra biên lai đang chờ và số đã trả chưa tăng. Chủ trọ xác nhận rồi kiểm tra tiền đã trả và công nợ cập nhật tương ứng. Xác nhận lại cùng biên lai cần giữ cùng kết quả.

Các kiểm thử tự động chạy trên dữ liệu giả lập với PostgreSQL cục bộ và repository mock. Kiểm thử trực tiếp qua hai phiên đăng nhập thật được thực hiện sau khi cài SQL trên Supabase.
