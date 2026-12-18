# Phát hành bản web

Mục tiêu: chủ trọ dùng web trên máy tính/điện thoại; người thuê đăng nhập, xem
hóa đơn và gửi yêu cầu kèm ảnh. Đây là hướng dẫn triển khai, không phải xác nhận
đã triển khai. Không đưa dữ liệu thật vào môi trường thử nghiệm.

## 1. Mã nguồn và cấu hình

- Quản lý dự án bằng repository riêng tư. `.gitignore` loại BAT local, cấu hình,
  token, backup và build. Kiểm tra staged diff trước khi commit.
- Dùng project Supabase thử nghiệm riêng với production. Chỉ cấu hình public
  URL/anon key trong `config/production.json`, theo file example.
- Không truyền service-role, DB password hoặc access token vào Flutter/dart-define.
- CI có sẵn tại `.github/workflows/ci.yml`; chỉ chạy khi đẩy lên GitHub.
- Không dùng bản build CI chứa `example.invalid` để phát hành.

## 2. Database: sao lưu, nâng cấp, kiểm tra

Sao lưu database trước khi nâng cấp và xuất ảnh từ từng Storage bucket bằng công
cụ quản trị tin cậy. Bản dump database KHÔNG chứa file ảnh trong Storage.
Có công cụ `scripts/backup.ps1 -OutputDirectory DUONG_DAN_MOI` để xuất archive DB
và toàn bộ file Storage, kèm manifest/checksum. Cần PostgreSQL CLI, Node và các biến
môi trường server `MOTEL_DATABASE_URL`, `MOTEL_SUPABASE_URL`, `MOTEL_SERVICE_ROLE_KEY`.
Thực hiện khi tạm dừng ghi dữ liệu để DB/ảnh cùng một mốc. Không ghi các biến này
vào lịch sử lệnh, log, frontend hoặc Git. Đặt backup ngoài repository trên ổ được
bảo vệ/mã hóa. Dấu `BACKUP_COMPLETE.txt` chỉ xác nhận xuất/đọc archive và hash ảnh;
không thay thế việc phục hồi thử.

Kiểm tra ảnh: `node scripts/storage-backup.mjs verify THU_MUC_STORAGE`.
Khôi phục ảnh vào project phục hồi riêng: đặt `MOTEL_RESTORE_TARGET_CONFIRM` bằng
đúng URL project đích rồi chạy `node scripts/storage-backup.mjs restore THU_MUC_STORAGE`.
Công cụ kiểm tra toàn bộ hash trước upload, tạo bucket riêng tư và không ghi đè
object đã có. Khôi phục DB bằng công cụ PostgreSQL phù hợp môi trường; kiểm tra
RLS, Auth và Storage sau đó. Không chạy restore lên production để thử nghiệm.

Giữ bản sao ở nơi khác máy chủ, giới hạn người truy cập. Thử khôi phục vào môi
trường riêng trước lần phát hành đầu và định kỳ sau đó.

`database/migration_manifest.json` là thứ tự chuẩn. Với database trống, chạy toàn
bộ `fresh_install`. Với hệ thống đã có `tenant_accounts.sql`, chạy tuyến
`upgrade_from_tenant_accounts`; migration ledger sẽ bỏ qua các file đã áp dụng
đúng checksum. Không chạy lại baseline trên dữ liệu
đang dùng; không chạy script portal cũ sau tenant_accounts hoặc script billing cũ
sau release_finance. Database thiếu một tính năng phải được bổ sung đúng thứ tự
trước khi chọn Upgrade. Bản này có migration cuối
`tenant_portal_user_features.sql` cho lịch sử chỉ số 12 tháng và đánh giá theo
từng lần xử lý yêu cầu; các tuyến nâng cấp trong manifest sẽ áp dụng migration đó.

```powershell
./scripts/migrate.ps1 -Mode Plan
# Đặt MOTEL_DATABASE_URL trong môi trường bảo mật, không ghi vào Git/lịch sử lệnh.
./scripts/migrate.ps1 -Mode Upgrade -BackupConfirmed
# Chỉ dành cho database TRỐNG:
./scripts/migrate.ps1 -Mode Fresh -BackupConfirmed
```

Script thực thi từng file và ledger trong cùng transaction, dừng/rollback file khi
lỗi; checksum phát hiện script đã áp dụng bị sửa. Các file trước đó đã commit
được giữ nguyên để tiếp tục đúng thứ tự. Không tự coi bước lỗi là đã hoàn thành. Có thể chạy từng file trong SQL Editor
theo manifest nếu không có psql; sau cùng chạy `database/verify_release.sql`.

### Đối soát tiền trước nâng cấp

Từ bản này, `total = subtotal` chỉ là tiền kỳ của chính hóa đơn. `previous_balance`
là thông tin tham khảo và KHÔNG cộng lại vào tổng phải thu. Thanh toán nợ ở từng
hóa đơn gốc. Báo cáo cộng số dư các hóa đơn gốc một lần.

Migration dừng nếu hóa đơn cũ đã thu lớn hơn tiền kỳ đó (`paid_amount > subtotal`).
Trường hợp này có thể là khoản thu nợ gộp từng được ghi vào hóa đơn mới. Quản trị
viên phải đối chiếu biên nhận, phân bổ khoản thu về hóa đơn gốc và kiểm tra tổng
tiền thu không đổi; không xóa tiền để vượt qua kiểm tra. Giữ bản sao và nhật ký
đối soát. Không tự chuyển tiền của người thuê bằng một script suy đoán.

Tiền thuê/nước khoán/dịch vụ tính trọn kỳ theo cấu hình khi lập. Giá điện/nước
đồng hồ lấy giá có hiệu lực tại ĐẦU kỳ. Ngày hết hạn hợp đồng là nhắc việc;
`ended_at` mới là ngày kết thúc thực tế. Chưa tự chia tiền thuê theo ngày ở.
Khi lập bù tháng cũ, phải đối chiếu giá thuê, dịch vụ, số lượng và các phụ lục vì
những cấu hình này chưa có đầy đủ lịch sử giá theo từng kỳ. Không lập bù hàng loạt
nếu cấu hình đã đổi mà chưa đối soát.

## 3. Auth, Storage và Edge Functions

Làm theo `database/TENANT_ACCOUNTS_SETUP.md`. Bật Phone provider theo hướng dẫn;
chủ trọ cấp tài khoản, không dùng tra cứu số phòng/SĐT công khai cũ.

Thiết lập Site URL đúng tên miền production và thêm redirect URL:
`https://TEN_MIEN/#/login`, `https://TEN_MIEN/#/reset-password` (thêm tiền tố thư mục
nếu host ở subpath). Dùng SMTP đã cấu hình để kiểm tra email xác nhận/khôi phục
thực tế. Link xác nhận, recovery PKCE và việc mở link từ thiết bị khác phải được
nghiệm thu với cấu hình Auth của project; không hạ bảo mật để bỏ qua lỗi.

Các function nằm trong manifest. Deploy bằng CLI vào đúng project, sử dụng
`supabase/config.toml`; từng function tự kiểm tra quyền phía server.

```powershell
supabase functions deploy tenant-accounts --project-ref YOUR_PROJECT_REF
supabase functions deploy tenant-request-evidence --project-ref YOUR_PROJECT_REF
supabase functions deploy send-debt-push --project-ref YOUR_PROJECT_REF
supabase functions deploy send-debt-sms --project-ref YOUR_PROJECT_REF
supabase functions deploy cleanup-tenant-request-uploads --project-ref YOUR_PROJECT_REF
```

VAPID, nhà cung cấp SMS và các server secret chỉ đặt trong Supabase secrets.
Đọc tên biến trong function; không bật gửi SMS nếu chưa cấu hình nhà cung cấp.
Đặt lịch cleanup ảnh tạm mỗi giờ bằng scheduler quản trị, chỉ dùng service-role
ở phía server. Không nhúng token vào web hoặc repository. Nhắc nợ trên giao diện
vẫn cần thao tác gửi; không quảng bá là tự động theo lịch khi chưa cấu hình lịch.

## 4. Kiểm tra và đóng gói

```powershell
./scripts/release.ps1 -Flutter 'F:/Flutter SDK/flutter/bin/flutter.bat'
```

Phải đạt Flutter tests, SQL/Edge tests, analyze không có error/warning và build
release. Info lint còn tồn tại được theo dõi riêng. Bộ SQL chạy PostgreSQL PGlite
và mock Auth/Storage: không thay thế kiểm tra concurrency và Supabase staging thật.

Đưa `build/web` lên hosting HTTPS; có mẫu cấu hình tại `deployment/nginx.conf`.
Không cache dài index/bootstrap/main/push worker. Kiểm tra nâng cấp từ bản cũ,
đăng ký push và trình duyệt đang mở lâu. Chỉ dùng public client key khi build.

### Tự động cập nhật web (Cloudflare Pages)

Mỗi lần đẩy lên `main`, workflow `.github/workflows/ci.yml` chạy kiểm thử; nếu đạt,
job `deploy` build và đưa `build/web` lên project Pages `quan-li-nha-tro`. Pull
request chỉ chạy kiểm thử, không deploy. Cần 4 repository secret trên GitHub
(Settings → Secrets and variables → Actions):

- `CLOUDFLARE_API_TOKEN`: token Cloudflare chỉ có quyền *Account → Cloudflare Pages → Edit*.
- `CLOUDFLARE_ACCOUNT_ID`: Account ID của tài khoản Cloudflare.
- `SUPABASE_URL`, `SUPABASE_ANON_KEY`: đúng giá trị public trong `config/production.json`.

Không đặt service-role hay mật khẩu database vào các secret này. Muốn deploy lại
bản đang có: tab Actions → chọn lần chạy → *Re-run all jobs*.

## 5. Nghiệm thu trước khi mở cho người dùng

- Hai chủ trọ, hai nhà có cùng mã phòng: không đọc/sửa chéo dữ liệu; staff chỉ làm
  đúng quyền. Thử sửa ID trong API ngoài giao diện.
- Đăng ký/xác nhận email, quên mật khẩu, link hết hạn, đăng xuất, tài khoản người
  thuê, đặt lại/thu hồi quyền, kết thúc hợp đồng và phiên đang mở.
- Tạo nhà/phòng/hợp đồng; gia hạn; lập hóa đơn ba kỳ; thu một phần và thu hết;
  công nợ Dashboard/Báo cáo bằng tổng số dư hóa đơn gốc; kiểm tra CSV/Excel và in.
- Chỉ số thiếu/giảm, thiếu đơn giá, hai cửa sổ cùng lập hóa đơn, hai người cùng thu
  tiền/hoàn cọc, mất mạng sau khi gửi: không mất, nhân đôi hoặc thu vượt tiền.
- Gửi yêu cầu với 0/1/5 ảnh, ảnh lỗi/quá cỡ, mất mạng/thử lại, trả lời và lịch sử;
  link ảnh hết hạn, người không có quyền không xem được ảnh.
- Điện thoại màn hình nhỏ, nhập/xóa số bằng bàn phím thật, Chrome và trình duyệt
  người dùng thực tế. Kiểm tra cả khung trình duyệt Codex nếu sử dụng khung đó.
- Khôi phục DB và ảnh lên môi trường riêng; kiểm tra lại các liên kết sau khôi phục.

Ghi người thực hiện, ngày, kết quả và bằng chứng cho từng nhóm. Bắt đầu với một
nhóm chủ trọ nhỏ và số liệu đã đối soát, có đầu mối hỗ trợ, rồi mới mở rộng.

## 6. Vận hành và quay lui

Theo dõi lỗi client trong trình duyệt, log Edge Functions/Auth/DB và lỗi Storage;
thiết lập cảnh báo của môi trường hosting/Supabase. Không ghi mật khẩu, JWT, SĐT
đầy đủ hoặc nội dung ảnh vào log. Nhật ký invoices/payments được ghi ở database,
không cho client sửa/xóa. Khi báo lỗi, lưu thời điểm, chức năng, mã phòng đã ẩn
danh và mã request nếu có.

Nếu bản web lỗi, ngừng thao tác thu tiền, giữ log và quay về artifact web đã kiểm
tra TƯƠNG THÍCH schema mới. Không chạy lại migration cũ để rollback. Với thay đổi
tiền đã áp dụng, giữ bảo trì và phục hồi bản backup vào database thử để đối soát
trước khi quyết định phục hồi production. Lưu lại mọi giao dịch phát sinh sau backup.

Những bước cần quyền bên ngoài: Supabase admin/deploy, tên miền/HTTPS/hosting,
SMTP/SMS/push secrets, lịch chạy, sao lưu và nghiệm thu người dùng thật. Chưa có
bằng chứng hoàn thành các bước này thì trạng thái là **chờ triển khai/nghiệm thu**.
