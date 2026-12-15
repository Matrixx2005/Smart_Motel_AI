# Bản sửa quản lý: danh sách người thuê, chữ ký và ảnh phòng

**Nếu không tạo được nhà trọ mới:** chạy riêng [property_creation_fix.sql](property_creation_fix.sql)
trong Supabase SQL Editor. Bản vá này bổ sung hàm tạo nhà và quyền chủ sở hữu trong cùng giao dịch,
không cần triển khai tính năng tài khoản người thuê. Sau khi SQL chạy thành công, thử tạo nhà lại.

Bản sửa này giữ nguyên chức năng tài khoản đăng nhập của người thuê. Không sửa `tenant_accounts.sql`, các Edge Functions tài khoản hoặc màn hình đăng nhập.

## Bản vá riêng cho hồ sơ người thuê

Nếu cả **Thêm người thuê** và **Gán hồ sơ chưa có nhà** không hoạt động trên dự án đã có schema cơ bản và phân quyền, chạy [tenant_registry_fix.sql](tenant_registry_fix.sql) trong Supabase SQL Editor của đúng dự án. File này chỉ bổ sung hoặc sửa danh sách hồ sơ theo nhà, tạo hồ sơ và gán hồ sơ cũ. Nếu dùng biểu mẫu tạo hợp đồng của bản mới, áp dụng tiếp [property_contract_fix.sql](property_contract_fix.sql).

## Lưu hợp đồng khi có nhiều nhà trọ

Chạy [property_contract_fix.sql](property_contract_fix.sql) sau [management_fixes.sql](management_fixes.sql) trên cùng project. Bản vá hợp đồng sử dụng danh sách người thuê theo nhà trong `tenant_property_links`. Nếu mới chạy `property_creation_fix.sql`, cần áp dụng `management_fixes.sql` trước. Bản vá hợp đồng có thể chạy lại và không yêu cầu cập nhật Edge Functions.

Tạo người thuê ngay trong biểu mẫu hợp đồng sẽ lưu cả hồ sơ, liên kết và hợp đồng trong cùng giao dịch. Nếu thử lại cùng nội dung sau lỗi kết nối, ứng dụng gửi lại mã yêu cầu cũ. Hồ sơ đã phát sinh từ lần lưu dở trước đây vẫn nằm trong danh sách của nhà tương ứng. Có thể chọn hồ sơ đó ở mục **Có sẵn** khi lập hợp đồng.

## Triển khai

Sau khi đã có `release_finance.sql`, chạy toàn bộ [management_fixes.sql](management_fixes.sql) trong Supabase SQL Editor trên đúng project ứng dụng đang dùng. Có thể chạy lại file; mỗi lần chạy nằm trong một transaction. Sau đó khởi động lại ứng dụng bằng `run_web.bat` hoặc build/publish bản web mới theo quy trình hiện có.

Không cần deploy thêm Edge Function cho bản sửa này. Các thao tác mới dùng RPC có kiểm tra quyền ở database. Cần triển khai SQL trước khi dùng giao diện mới: không tự lùi về cách truy vấn toàn bộ người thuê khi thiếu RPC, vì làm vậy sẽ trộn danh sách các nhà.

`migration_manifest.json` đã bổ sung file này cho cài mới và nâng cấp. Phần tài khoản người thuê vẫn giữ nguyên trong manifest cũ, không cần triển khai lại riêng chỉ để áp dụng bản sửa quản lý.

## 1. Danh sách người thuê

- Danh sách theo nhà đang chọn, được tải lại khi đổi nhà hoặc đổi tài khoản quản lý; không giữ cache danh sách sau khi rời trang.
- Hồ sơ mới được tạo và gán nhà trong cùng giao dịch.
- Hồ sơ cũ từng thuộc hợp đồng được gán vào các nhà có hợp đồng đó, kể cả hợp đồng lịch sử.
- Hồ sơ cũ chưa có hợp đồng: tự gán nếu người tạo chỉ sở hữu đúng một nhà còn hoạt động. Trường hợp không xác định được nhà, hồ sơ vẫn được giữ nguyên.
- Trong tab **Người thuê**, chọn **Gán hồ sơ chưa có nhà** để gán các hồ sơ chưa xác định do chính bạn tạo. Không tự chuyển hồ sơ đã thuộc nhà khác.
- Người có nhiều hợp đồng ở nhiều nhà vẫn có thể xuất hiện ở từng nhà liên quan; đây là cùng một hồ sơ lịch sử, không phải bản sao độc lập.
- Phòng, người thuê và hợp đồng được tải theo từng lô, tiếp tục đến khi hết dữ liệu để tránh bị cắt danh sách bởi giới hạn trả về của API. Đây là phân lô tải dữ liệu; chưa phải tìm kiếm/phân trang hoàn toàn trên server cho mọi màn hình.

## 2. Chữ ký hợp đồng

- Tài khoản quản lý không còn nút ký phía người thuê. Chủ trọ/quản lý chỉ ký bên cho thuê; nhân viên chỉ xem.
- Database chặn ký thay người thuê, chặn ghi đè chữ ký đã có và ghi người ký/thời gian ký bên cho thuê bằng thông tin trên server.
- Chữ ký cũ được giữ nguyên. Bản sửa không xác nhận lại nguồn gốc những chữ ký đã lưu trước đó.
- Chưa bổ sung luồng người thuê tự ký, vì phần tài khoản người thuê đang được giữ nguyên theo yêu cầu. Khi chưa có chữ ký bên thuê, hợp đồng không được báo đã ký đủ hai bên.

## 3. Ảnh phòng

- Hủy hộp chọn file trả về bình thường; lỗi đọc ảnh và ảnh quá 5MB có thông báo thay vì tiếp tục chờ.
- Kiểm tra chữ ký dữ liệu JPG/PNG/WebP trước khi gửi file; giới hạn dung lượng được kiểm tra trước khi đọc file vào bộ nhớ.
- Đăng ký metadata ảnh và đổi ảnh đại diện được kiểm tra quyền và khóa theo phòng trên server. Đổi ảnh đại diện không còn hai cập nhật riêng có thể bị gián đoạn giữa chừng.
- Nếu database xác nhận không lưu được metadata, ứng dụng cố xóa file vừa tải để tránh file thừa. Nếu mất kết nối và không biết server đã lưu hay chưa, giữ file để tránh xóa nhầm ảnh đã lưu. Lỗi dọn file cũng cần đối chiếu Storage khi bảo trì; không có giao dịch chung giữa Storage và PostgreSQL.

## Kiểm tra sau cập nhật

1. Đổi giữa hai nhà, kiểm tra danh sách người thuê đúng từng nhà; gán một hồ sơ chưa có nhà.
2. Đăng xuất quản lý A, đăng nhập B trên cùng trình duyệt; danh sách không còn dữ liệu cache của A.
3. Thử ký hợp đồng bằng chủ trọ và nhân viên; không có thao tác ký thay người thuê.
4. Mở chọn ảnh rồi Hủy; thử file giả ảnh hoặc quá 5MB; thử đổi ảnh đại diện.
5. Kiểm tra danh sách trên dữ liệu nhiều hơn một lô trả về.

Kiểm thử tự động: `flutter test --no-pub` và `npm --prefix test/sql test`. Các bài SQL chạy trên database giả lập cục bộ, không thay đổi Supabase thật.
