// Cài đặt THẬT cho nền tảng web — chỉ được import khi build chạy trong trình
// duyệt (xem lựa chọn import có điều kiện trong `csv_export.dart`).
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Tạo file CSV từ [csvContent] và kích hoạt trình duyệt tải xuống với tên
/// [filename]. Luôn trả về `true` trên web.
bool downloadCsv(String filename, String csvContent) {
  // Thêm BOM để Excel nhận đúng UTF-8 (có dấu tiếng Việt).
  final blob = web.Blob(['﻿$csvContent'.toJS].toJS,
      web.BlobPropertyBag(type: 'text/csv;charset=utf-8'));
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = filename
    ..style.display = 'none';
  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(url);
  return true;
}

/// Tải một file nhị phân (ví dụ Excel .xlsx) qua trình duyệt.
bool downloadBytes(String filename, Uint8List bytes, String mimeType) {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = filename
    ..style.display = 'none';
  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(url);
  return true;
}
