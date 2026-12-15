/// In hóa đơn đa nền tảng — chọn cài đặt THẬT (dart:html, mở tab mới
/// + `window.print()`) khi build cho web, dùng cài đặt dự phòng ở các
/// nền tảng khác. Cùng kỹ thuật "conditional import" đã dùng cho
/// `csv_export.dart` — cả hai file đích đều có sẵn trong SDK nên
/// KHÔNG cần thêm package mới / không cần chạy lại `flutter pub get`.
library;

export 'invoice_print_stub.dart'
    if (dart.library.html) 'invoice_print_web.dart';
