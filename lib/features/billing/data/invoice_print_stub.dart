/// Cài đặt dự phòng cho các nền tảng KHÔNG phải web (Android/iOS/
/// desktop) — nơi chưa có cách mở tab/in trực tiếp từ trình duyệt.
/// Chưa hỗ trợ xuất PDF ở các nền tảng này (cần thêm package như
/// `printing`/`pdf`, sẽ bổ sung khi cần bản mobile). Trả về `false`
/// để UI báo người dùng biết thao tác chưa khả dụng.
bool printInvoiceHtml(String htmlContent) => false;
