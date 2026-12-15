/// Đăng ký Web Push (VAPID) đa nền tảng — chọn cài đặt THẬT
/// (`dart:html`, Notification + Service Worker + PushManager API của
/// trình duyệt) khi build cho web, dùng cài đặt dự phòng (báo "không
/// hỗ trợ") ở các nền tảng khác. Conditional export chuẩn của Dart,
/// cùng mẫu với `lib/features/rooms/data/image_picker.dart`.
library;

export 'push_subscription_stub.dart'
    if (dart.library.html) 'push_subscription_web.dart';
