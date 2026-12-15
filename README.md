# Quản lý nhà trọ

> **Bản sửa quản lý:** danh sách người thuê theo nhà và phiên quản lý,
> chặn ký thay người thuê, xử lý lỗi ảnh và tải danh sách theo lô.
> Cần áp dụng [hướng dẫn cập nhật quản lý](database/MANAGEMENT_FIXES_SETUP.md).
> Phần tài khoản đăng nhập người thuê được giữ nguyên.

Ứng dụng Flutter Web + Supabase cho chủ trọ, nhân viên và người thuê.

**Triển khai và điều kiện phát hành:** [docs/RELEASE.md](docs/RELEASE.md).
**Hướng dẫn sử dụng:** [docs/USER_GUIDE.md](docs/USER_GUIDE.md).

Đã có: quản lý nhiều nhà/phòng, người thuê và hợp đồng/gia hạn, điện nước/dịch vụ,
hóa đơn/thanh toán/cọc, chi phí/sổ quỹ/báo cáo, thành viên, bảo trì/tài sản,
mẫu hợp đồng/phụ lục/bàn giao, cổng người thuê với lịch sử điện nước, gửi biên
nhận thanh toán và đánh giá yêu cầu hỗ trợ.

Mã nguồn và kiểm thử cục bộ không chứng minh backend đã triển khai. Chưa phát hành
cho người dùng thật khi checklist triển khai, đối soát dữ liệu và nghiệm thu chưa đạt.

## Chạy và kiểm tra

Trên máy hiện tại, mở `run_local.bat` để chạy ở localhost (hoặc dùng BAT cũ).
Giao diện thống nhất gồm sidebar, tìm chức năng Ctrl K, Dashboard có biểu đồ và
tỷ lệ lấp đầy, phòng dạng thẻ/bảng và biểu mẫu responsive. Ảnh kiểm tra giao diện
được tạo tại `build/ui_review` bằng test `workspace_ui_test.dart` khi bật
`UPDATE_UI_PREVIEWS=1`; dữ liệu trong các ảnh là dữ liệu kiểm thử.


Flutter SDK >= 3.3; dùng phiên bản ổn định đã chạy trong CI. Cài Node.js cho bộ kiểm thử SQL.

```powershell
flutter pub get
flutter test --no-pub
npm --prefix test/sql ci
npm --prefix test/sql test
flutter analyze --no-fatal-infos
flutter run -d chrome --dart-define-from-file=config/production.json
```

Sao chép `config/production.example.json` thành cấu hình riêng (không commit).
Không bao giờ đưa service-role key vào frontend. `SUPABASE_ANON_KEY` là khóa client;
quyền dữ liệu phải được bảo vệ ở database/Edge Functions.

## Dữ liệu tài chính

Từ bản release hardening, `invoices.total = subtotal`: mỗi hóa đơn chỉ thu tiền kỳ
đó. `previous_balance` là thông tin tham khảo; thanh toán nợ ở hóa đơn gốc.
Chạy `database/release_finance.sql` sau các script tính năng; đọc hướng dẫn đối soát
trước khi áp dụng trên dữ liệu cũ. Không chạy lại script cũ sau migration mới.

## Tài liệu backend

- [Tài khoản người thuê](database/TENANT_ACCOUNTS_SETUP.md)
- [Yêu cầu và ảnh minh chứng](database/TENANT_REQUESTS_V2_SETUP.md)
- [Cổng người thuê v3: QR thanh toán, gia hạn, trao đổi](database/TENANT_PORTAL_V3_SETUP.md)
- [Nhóm chung và chat riêng từng phòng](database/GROUP_CHAT_SETUP.md)
- [Thứ tự migration](database/migration_manifest.json)

Android/iOS riêng và đối soát chuyển khoản ngân hàng tự động chưa nằm trong bản web này.
