import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Kích hoạt trình duyệt tải [bytes] về với tên [filename].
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
