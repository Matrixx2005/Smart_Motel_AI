/// Xuất CSV đa nền tảng — chọn cài đặt THẬT (dart:html, tải file qua
/// trình duyệt) khi build cho web, dùng cài đặt dự phòng ở các nền
/// tảng khác. Đây là kỹ thuật "conditional import" chuẩn của Dart: cả
/// hai file đích đều đã có sẵn trong SDK (dart:html) nên KHÔNG cần
/// thêm package mới / không cần chạy lại `flutter pub get`.
library;

export 'csv_export_stub.dart' if (dart.library.html) 'csv_export_web.dart';
