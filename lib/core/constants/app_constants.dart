/// Các hằng số dùng chung trong app.
class AppConstants {
  AppConstants._();

  static const String appName = 'Quản lý nhà trọ';

  // Độ rộng tối thiểu để hiển thị layout dạng sidebar (desktop/web).
  // Dưới ngưỡng này nên chuyển sang layout gọn cho mobile.
  static const double desktopBreakpoint = 900;
}
