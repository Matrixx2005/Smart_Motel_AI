// Cài đặt THẬT cho nền tảng web — chỉ được import khi build chạy trong trình
// duyệt (xem lựa chọn import có điều kiện trong `invoice_print.dart`).
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Mở [htmlContent] trong một tab mới và tự động gọi lệnh in của trình duyệt.
/// Người dùng chọn "Lưu dưới dạng PDF" (hoặc máy in thật) ngay trong hộp thoại
/// in. HTML được đưa vào Blob URL kèm script tự in sau khi trang tải xong.
bool printInvoiceHtml(String htmlContent) {
  const autoPrint =
      '<script>window.addEventListener("load",function(){setTimeout(function(){window.print();},300);});</script>';
  final blob = web.Blob([htmlContent.toJS, autoPrint.toJS].toJS,
      web.BlobPropertyBag(type: 'text/html'));
  final url = web.URL.createObjectURL(blob);
  web.window.open(url, '_blank');
  return true;
}
