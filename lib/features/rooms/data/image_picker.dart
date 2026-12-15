/// Chọn ảnh đa nền tảng — chọn cài đặt THẬT (dart:html, hộp thoại
/// chọn file/chụp ảnh của trình duyệt) khi build cho web, dùng cài đặt
/// dự phòng ở các nền tảng khác. Conditional export chuẩn của Dart —
/// không cần thêm package mới / không cần chạy lại `flutter pub get`.
library;

export 'image_picker_stub.dart' if (dart.library.html) 'image_picker_web.dart';
