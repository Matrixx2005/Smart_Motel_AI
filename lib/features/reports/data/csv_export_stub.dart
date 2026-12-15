/// Cài đặt dự phòng cho các nền tảng KHÔNG phải web (Android/iOS/
/// desktop) — nơi chưa có cách tải file xuống qua trình duyệt. Chưa hỗ
/// trợ ghi file ra bộ nhớ máy ở các nền tảng này (cần thêm package như
/// `path_provider`/`share_plus`, sẽ bổ sung khi cần bản mobile export).
/// Trả về `false` để UI báo người dùng biết thao tác chưa khả dụng.
bool downloadCsv(String filename, String csvContent) => false;
