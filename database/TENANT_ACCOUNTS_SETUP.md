# Đăng nhập người thuê bằng số điện thoại hoặc email

Chức năng đã có mã nguồn và kiểm thử cục bộ. Cần triển khai SQL, Edge Functions và bật Phone Auth trên **cùng project Supabase ứng dụng đang dùng** trước khi sử dụng. Anon key trong `run_web.bat` chỉ dùng cho client, không đủ quyền chạy migration hoặc tạo tài khoản Auth.

## 1. Cập nhật database

Nếu các tính năng cổng người thuê hiện tại đã chạy được, chỉ cần bảo đảm đã triển khai `tenant_requests_v2.sql` theo [hướng dẫn v2](TENANT_REQUESTS_V2_SETUP.md), cùng `tenant_portal_extras.sql` và `debt_notifications.sql`.

Sau đó mở Supabase Dashboard → SQL Editor và chạy toàn bộ [tenant_accounts.sql](tenant_accounts.sql) **cuối cùng**. File chạy trong transaction và có thể chạy lại. Không chạy lại các migration cổng người thuê cũ sau file này vì chúng có thể mở lại API công khai.

Migration bổ sung tài khoản và quyền theo ID tài khoản–hợp đồng–người thuê, khóa các RPC tra cứu công khai cũ, giữ nguyên dữ liệu hợp đồng/hóa đơn/yêu cầu hiện có. Đăng ký push người thuê cũ chưa xác thực sẽ bị xóa; người thuê đăng nhập rồi bấm bật thông báo lại. Push của chủ trọ được giữ lại.

## 2. Bật đăng nhập điện thoại

Ứng dụng cấp tài khoản đã xác nhận qua Admin API và đăng nhập bằng mật khẩu. Luồng này không yêu cầu gửi SMS. Giữ cơ chế xác nhận điện thoại cho các luồng tự đăng ký.

Nếu Dashboard yêu cầu cấu hình nhà cung cấp SMS, quản trị viên có thể thử cập nhật riêng cờ Phone qua [Supabase Management API](https://supabase.com/docs/reference/api/v1-update-auth-service-config). Ví dụ PowerShell sau dùng token quản trị nhập tại máy và chỉ thay đổi cờ đăng nhập điện thoại:

```powershell
$projectRef = 'YOUR_PROJECT_REF'
$managementToken = Read-Host 'Supabase personal access token' -AsSecureString
try {
    Invoke-RestMethod -Method Patch -Authentication Bearer -Token $managementToken `
        -Uri "https://api.supabase.com/v1/projects/$projectRef/config/auth" `
        -ContentType 'application/json' -Body '{"external_phone_enabled":true}' |
        Select-Object external_phone_enabled
} finally {
    $managementToken.Dispose()
}
```

Chỉ tiếp tục thử đăng nhập sau khi cờ đã bật. Nếu Management API trả lỗi yêu cầu nhà cung cấp SMS, lưu lại mã lỗi để kiểm tra cấu hình dự án. Nhập token trong PowerShell cục bộ, không đưa token vào mã nguồn hoặc cuộc trò chuyện.

Ứng dụng tạo tài khoản qua Admin API với `phone_confirm: true` sau khi kiểm tra quyền của chủ trọ. Luồng đăng nhập gọi `signInWithPassword(phone, password)`; không gọi gửi OTP và không ép đổi mật khẩu. Mật khẩu tối thiểu 8 ký tự và còn phải đáp ứng chính sách mật khẩu trong project.

Nguồn chính thức: [Supabase password authentication](https://supabase.com/docs/guides/auth/passwords), [Admin createUser](https://supabase.com/docs/reference/javascript/auth-admin-createuser).

Để người thuê thêm email đăng nhập, bật Email provider và xác nhận email trong Supabase Auth. Giữ Secure email change. Cấu hình dịch vụ gửi email cho địa chỉ người thuê và cho phép URL quay lại cổng người thuê trong Authentication → URL Configuration.

Người thuê đăng nhập lần đầu bằng SĐT do chủ trọ cấp, chọn biểu tượng **Thêm email đăng nhập** tại **Phòng của tôi** và xác nhận qua hộp thư. Sau đó họ có thể đăng nhập bằng SĐT hoặc email với mật khẩu của cùng tài khoản. Quyền phòng vẫn gắn với ID tài khoản. [Supabase Flutter updateUser](https://supabase.com/docs/reference/dart/auth-updateuser)

## 3. Triển khai Edge Functions

Dùng Supabase CLI đã đăng nhập tài khoản có quyền deploy. Chạy tại thư mục dự án, thay `YOUR_PROJECT_REF` bằng project ref thực tế:

```powershell
supabase login
supabase functions deploy tenant-accounts --project-ref YOUR_PROJECT_REF
supabase functions deploy tenant-request-evidence --project-ref YOUR_PROJECT_REF
supabase functions deploy send-debt-push --project-ref YOUR_PROJECT_REF
```

Ba hàm dùng các biến môi trường Supabase có sẵn: `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`. Hàm push vẫn cần các secrets VAPID đã cấu hình trước đó. Không đưa service-role key vào Flutter, file BAT hoặc Git.

`tenant-accounts` và `tenant-request-evidence` tự kiểm tra JWT bằng `auth.getUser()` và kiểm tra quyền ở database. Không thay chúng bằng phiên bản cũ sau khi triển khai.

## 4. Cách dùng

1. Chủ trọ đăng nhập bằng email như hiện tại, chọn đúng nhà trọ.
2. Vào **Người thuê & hợp đồng → Hợp đồng → Tài khoản người thuê** ở hợp đồng đang hiệu lực.
3. Chọn người thuê có SĐT di động Việt Nam hợp lệ, nhập mật khẩu từ 8 đến 72 ký tự, bấm **Cấp quyền**. Đây cũng là bước chủ trọ xác nhận đúng người và đúng phòng.
4. Giao SĐT và mật khẩu trực tiếp cho người thuê.
5. Người thuê mở **Bạn là người thuê? Đăng nhập tại đây**, nhập SĐT/mật khẩu. `090…`, `8490…`, `+8490…` dùng chung một danh tính.
6. Người thuê tự vào **Phòng của tôi**. Nếu có nhiều hợp đồng được cấp quyền, danh sách chọn chỉ chứa những nhà/phòng đó.
7. **Đặt lại mật khẩu** thay mật khẩu Auth; chủ trọ không xem lại mật khẩu đã lưu. **Thu hồi quyền** chỉ thu hồi hợp đồng/người thuê được chọn.

## 5. Quy tắc nhiều nhà, nhiều chủ

- Một SĐT là một tài khoản Auth trên toàn hệ thống. Cấp thêm hợp đồng cho SĐT đã có tài khoản sẽ **giữ mật khẩu hiện tại**, không dùng mật khẩu vừa nhập để ghi đè.
- Nếu tài khoản còn quyền ở nhà của chủ khác, không chủ nào được tự đặt lại mật khẩu toàn cục. Quản trị viên cần xác minh trực tiếp và xử lý khôi phục bằng Supabase Auth. Đây là giới hạn có chủ đích để một chủ không chiếm tài khoản dùng ở nhà khác.
- Cấp quyền luôn lấy SĐT từ người thuê trong hợp đồng; không tự nối quyền chỉ vì người dùng nhập trùng SĐT. SĐT là tên đăng nhập, quyền dựa trên ID tài khoản và hợp đồng.
- Sửa SĐT trong hồ sơ không tự chuyển tài khoản hoặc chuyển quyền sang người khác. Khi đổi danh tính đăng nhập, thu hồi quyền cũ rồi cấp lại cho SĐT mới. Số điện thoại tái sử dụng cần quản trị viên xác minh trước khi chuyển giao tài khoản Auth.
- Hợp đồng kết thúc, người thuê chuyển ra, ngày chuyển vào chưa tới, nhà/phòng/người thuê bị xóa mềm: quyền truy cập bị chặn ở backend với phiên đang đăng nhập. Gia hạn trên cùng ID hợp đồng giữ liên kết; tạo hợp đồng mới cần cấp quyền cho hợp đồng mới.
- Giao diện kiểm tra lại phòng mỗi 30 giây và khi bấm tải lại. Dữ liệu đã hiển thị không thể thu hồi khỏi ảnh chụp/bộ nhớ của thiết bị, nhưng các yêu cầu tiếp theo sẽ bị chặn ngay. Link ảnh đã ký có hạn tối đa 10 phút.
- Thông báo push chỉ gửi cho tài khoản vẫn còn quyền ở thời điểm lấy danh sách gửi; quyền cũ không được dùng để nhận thông báo của người thuê mới.

## 6. Kiểm tra sau triển khai

Tạo hai nhà có cùng mã phòng, cấp hai tài khoản khác nhau. Đăng nhập từng tài khoản bằng cửa sổ riêng và kiểm tra:

- Chỉ thấy đúng nhà/phòng được cấp, không vào dashboard quản lý.
- Không đăng nhập thì `/tra-cuu` chuyển tới `/tenant-login`.
- Không thể gọi `tenant_portal_lookup` cũ hoặc đọc hợp đồng khác bằng cách sửa ID.
- Gửi yêu cầu, đính kèm ảnh, xem lịch sử và nhận push vẫn hoạt động ở phòng được cấp.
- Thu hồi quyền/kết thúc hợp đồng chặn lượt đọc/ghi tiếp theo; giao diện tự xóa dữ liệu ở lần làm mới kế tiếp.
- Đặt lại mật khẩu: mật khẩu cũ không dùng cho lần đăng nhập mới, mật khẩu mới dùng được; không có bước bắt buộc đổi mật khẩu.

Kiểm thử cục bộ:

```powershell
flutter test --no-pub
cd test/sql
npm test
```

Các bài SQL chạy trên PostgreSQL giả lập cục bộ (PGlite), không truy cập database thật. Kiểm thử Edge Functions dùng mock Admin API; vẫn cần kiểm tra đăng nhập/tạo tài khoản trên project thật sau deploy để xác nhận cấu hình Phone provider, mật khẩu và secrets.
