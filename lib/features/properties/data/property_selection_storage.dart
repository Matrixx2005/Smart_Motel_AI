/// Lưu/đọc ID nhà trọ đang chọn (để giữ lựa chọn qua lần tải lại
/// trang) — chọn cài đặt THẬT (dart:html, `window.localStorage`) khi
/// build cho web, dùng cài đặt dự phòng (không lưu được, luôn trả về
/// `null`) ở các nền tảng khác. Cùng kỹ thuật "conditional import" đã
/// dùng cho `csv_export.dart`/`invoice_print.dart` — không cần thêm
/// package mới.
library;

export 'property_selection_storage_stub.dart'
    if (dart.library.html) 'property_selection_storage_web.dart';
