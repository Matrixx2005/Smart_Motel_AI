// Cài đặt THẬT cho nền tảng web — chỉ được import khi build chạy trong trình
// duyệt (xem lựa chọn import có điều kiện trong `contract_print.dart`).
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Mở [htmlContent] trong một tab mới và tự động gọi lệnh in của trình duyệt.
bool printContractHtml(String htmlContent) {
  const autoPrint =
      '<script>window.addEventListener("load",function(){setTimeout(function(){window.print();},300);});</script>';
  final blob = web.Blob([htmlContent.toJS, autoPrint.toJS].toJS,
      web.BlobPropertyBag(type: 'text/html'));
  final url = web.URL.createObjectURL(blob);
  web.window.open(url, '_blank');
  return true;
}
