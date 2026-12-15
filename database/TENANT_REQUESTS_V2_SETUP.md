# Cập nhật Yêu cầu người thuê và ảnh minh chứng

## 1. Cập nhật cơ sở dữ liệu (bắt buộc)

Trong Supabase SQL Editor của đúng dự án, chạy toàn bộ
`database/tenant_requests_v2.sql` **sau** `tenant_portal_requests.sql` và
`tenant_portal_extras.sql`. Hai file cũ là điều kiện tiên quyết nếu chưa từng cài
tính năng này. Không chạy lại các file cũ sau file v2 vì chúng mở lại luồng upload cũ.

File v2 chạy trong transaction và có thể chạy lại. Yêu cầu/ảnh cũ được giữ nguyên;
ảnh đơn cũ được đưa vào bộ sưu tập ảnh. Bản v2 đóng RPC và quyền upload mở cũ.
Cần cập nhật SQL trước khi dùng giao diện mới, rồi tải lại trang trình duyệt.
Không cần `flutter pub get`; không thêm dependency cho ứng dụng Flutter.

## 2. Triển khai hàm xem ảnh cho người thuê (bắt buộc để xem lại ảnh đã gửi)

Từ thư mục gốc dự án với Supabase CLI đã đăng nhập:

```powershell
supabase functions deploy tenant-request-evidence --project-ref YOUR_PROJECT_REF
supabase functions deploy cleanup-tenant-request-uploads --project-ref YOUR_PROJECT_REF
```

Thay `YOUR_PROJECT_REF` bằng mã dự án Supabase đang dùng. Giữ xác thực JWT mặc định;
không thêm `--no-verify-jwt`. Supabase cấp sẵn `SUPABASE_URL` và
`SUPABASE_SERVICE_ROLE_KEY` cho Edge Functions. **Không đặt service-role key vào
`run_web.bat`, mã Flutter, URL hay kho mã.**

Hàm xem ảnh xác thực lại mã phòng + số điện thoại + đúng hợp đồng, rồi chỉ ký các
ảnh thực sự gắn với hợp đồng đó. URL hết hạn sau 10 phút; giao diện tự xin lại sau
8 phút. Chủ trọ/nhân viên xem ảnh qua RLS của Storage, URL hết hạn sau 1 giờ.

## 3. Dọn ảnh tải dở

Đặt lịch phía máy chủ gọi POST tới
`/functions/v1/cleanup-tenant-request-uploads` mỗi giờ. Header Authorization dùng
`Bearer <service-role key>` lấy từ secret/vault của máy chủ. Không gọi hàm dọn dẹp
từ Flutter hoặc cổng người thuê.

Mỗi lần dọn tối đa 100 lượt tải dở, chỉ lấy lượt chưa tạo yêu cầu và đã hết hạn
hơn 1 giờ. Hàm xóa bằng Storage API trước, rồi xóa lượt tải; nếu Storage lỗi thì
giữ lượt tải để lần sau thử lại. Không xóa ảnh của yêu cầu đã gửi. Ảnh rác có từ
luồng cũ không tự bị xóa vì không có chứng cứ để kết luận quyền sở hữu/đang sử dụng.

## 4. Luồng sử dụng

- Người thuê tra cứu hợp đồng, chọn loại, nhập 5–2.000 ký tự; có thể chọn/chụp tối
  đa 5 ảnh JPG/PNG/WebP, mỗi ảnh tối đa 5MB; xem trước và bỏ từng ảnh trước khi gửi.
- Mất mạng: giữ nội dung/ảnh và bấm gửi lại. Cùng lượt gửi dùng cùng mã idempotency;
  máy chủ tái dùng ảnh đã tải và không tạo yêu cầu trùng. Đổi nội dung/ảnh sau lỗi
  sẽ tạo lượt gửi mới. Lượt tải có hiệu lực 30 phút; khi hết hạn, chọn nút tạo lượt
  mới để giữ bản nháp nhưng xin quyền tải mới.
- Chỉ người còn ở trong hợp đồng active và nhà trọ bật nhận yêu cầu được gửi mới.
  Định danh hợp đồng được truyền rõ ràng, không tự chọn lại theo mã phòng trùng.
- Chủ trọ/quản lý tìm kiếm, lọc trạng thái/loại và phân trang 20 dòng. Nhân viên
  chỉ xem. Tiếp nhận, hoàn thành, mở lại và phản hồi đều được ghi lịch sử.
- Phản hồi được ghi rõ là nội dung người thuê nhìn thấy; sửa phản hồi không đổi
  trạng thái. Cập nhật dùng `updated_at` để phát hiện dữ liệu vừa bị người khác sửa.
- Danh sách, lịch sử và số đếm tự tải lại mỗi 30 giây khi đang được sử dụng; có nút
  làm mới thủ công. Sidebar và Dashboard hiện số yêu cầu cần chú ý.
- Tắt nhận yêu cầu mới vẫn giữ lịch sử và phản hồi. Người đã chuyển đi không có
  quyền gửi/xem ảnh bằng cặp thông tin cũ; kiểm tra tại SQL, không chỉ ẩn nút UI.

## 5. Kiểm thử

```powershell
flutter test --no-pub
flutter build web --no-pub
```

Kiểm thử PostgreSQL trong bộ nhớ, dùng dữ liệu giả, không cần máy chủ PostgreSQL
hay khóa Supabase. Chỉ bộ công cụ kiểm thử này cần Node.js và các dev dependency:

```powershell
npm --prefix test/sql install --ignore-scripts --no-audit --no-fund
npm --prefix test/sql test
```

Kiểm thử SQL chạy migration hai lần, quyền upload/xem/xử lý giữa các vai trò và
nhà trọ, hạn mức, hết hạn, gửi trùng và cập nhật đồng thời. Schema auth/Storage được
mô phỏng để chạy policy PostgreSQL thật; API upload và ký URL thực tế vẫn cần
kiểm tra trên Supabase staging sau khi triển khai. Không dùng hồ sơ người thuê
thật để thử gửi, đóng hoặc mở lại yêu cầu.
