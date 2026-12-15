import '../../../core/utils/currency_formatter.dart';
import '../../properties/domain/property.dart';
import '../domain/invoice.dart';
import '../domain/payment_info.dart';

/// Xây chuỗi HTML in được cho một hóa đơn — dùng chung cho mọi nền
/// tảng (không phụ thuộc `dart:html`). Nền tảng web sẽ mở chuỗi này
/// trong một tab mới và gọi `window.print()`, để người dùng chọn "Lưu
/// dưới dạng PDF" ngay trong hộp thoại in của trình duyệt — không cần
/// thêm package PDF nào (các thư viện như jsPDF không có font tiếng
/// Việt có dấu đầy đủ, còn in-qua-trình-duyệt dùng thẳng font hệ
/// thống nên hiển thị dấu tiếng Việt chính xác 100%).
String buildInvoiceHtml({
  required InvoiceView invoice,
  required Property property,
  String? tenantNames,
  PaymentInfo? payment,
}) =>
    buildInvoiceHtmlFromParts(
      invoice: invoice,
      propertyName: property.name,
      propertyAddress: property.address,
      tenantNames: tenantNames,
      payment: payment,
    );

/// Bản không phụ thuộc `Property` — dùng cho cổng người thuê (chỉ biết tên và
/// địa chỉ nhà trọ).
String buildInvoiceHtmlFromParts({
  required InvoiceView invoice,
  required String propertyName,
  String? propertyAddress,
  String? tenantNames,
  PaymentInfo? payment,
}) {
  String esc(String input) => input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  String fmtDate(DateTime? d) {
    if (d == null) return '—';
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  final periodLabel =
      'Tháng ${invoice.periodMonth.month}/${invoice.periodMonth.year}';

  final itemRows = invoice.items.map((item) {
    final qtyLabel = item.quantity == item.quantity.roundToDouble()
        ? item.quantity.toInt().toString()
        : item.quantity.toString();
    return '''
      <tr>
        <td>${esc(item.description)}</td>
        <td class="num">$qtyLabel</td>
        <td class="num">${formatCurrency(item.unitPrice)}</td>
        <td class="num">${formatCurrency(item.amount)}</td>
      </tr>''';
  }).join();

  final previousBalanceRow = invoice.previousBalance != 0
      ? '''
      <tr class="subtotal-row">
        <td colspan="3">Dư nợ kỳ trước (tham khảo, thu ở hóa đơn gốc)</td>
        <td class="num">${formatCurrency(invoice.previousBalance)}</td>
      </tr>'''
      : '';

  return '''
<!DOCTYPE html>
<html lang="vi">
<head>
<meta charset="UTF-8">
<title>Hóa đơn phòng ${esc(invoice.roomCode)} - $periodLabel</title>
<style>
  * { box-sizing: border-box; }
  body {
    font-family: -apple-system, 'Segoe UI', Roboto, Arial, sans-serif;
    color: #1a1a1a;
    margin: 0;
    padding: 32px;
  }
  .invoice { max-width: 700px; margin: 0 auto; }
  .brand { text-align: center; margin-bottom: 24px; }
  .brand h2 { margin: 0 0 4px; font-size: 20px; }
  .brand p { margin: 0; color: #555; font-size: 13px; }
  h1 { text-align: center; font-size: 22px; letter-spacing: 1px; margin: 24px 0; }
  .meta { display: flex; justify-content: space-between; flex-wrap: wrap; gap: 8px; margin-bottom: 20px; font-size: 14px; }
  .meta div { min-width: 45%; }
  .meta span.label { color: #666; }
  table { width: 100%; border-collapse: collapse; margin-bottom: 16px; }
  th, td { border: 1px solid #ccc; padding: 8px 10px; font-size: 13px; text-align: left; }
  th { background: #f2f2f2; }
  td.num, th.num { text-align: right; white-space: nowrap; }
  .subtotal-row td { font-weight: 600; background: #fafafa; }
  .total-row td { font-weight: 700; font-size: 15px; background: #eef4ff; }
  .status { display: inline-block; padding: 4px 10px; border-radius: 12px; font-size: 12px; background: #e0e0e0; }
  .pay-box { display: flex; gap: 20px; align-items: center; justify-content: space-between;
    margin-top: 24px; padding: 14px 16px; border: 1px solid #cfd8dc; border-radius: 8px; }
  .pay-box h3 { margin: 0 0 8px; font-size: 14px; }
  .pay-box .label { color: #666; }
  .pay-qr { text-align: center; font-size: 12px; color: #555; }
  .pay-qr img { width: 150px; height: 150px; object-fit: contain; display: block; margin: 0 auto 4px; }
  .footer-note { margin-top: 28px; font-size: 12px; color: #777; text-align: center; }
  .print-bar { text-align: center; margin-bottom: 20px; }
  .print-bar button {
    padding: 10px 20px; font-size: 14px; border: none; border-radius: 6px;
    background: #1565C0; color: white; cursor: pointer;
  }
  @media print {
    .print-bar { display: none; }
    body { padding: 0; }
  }
</style>
</head>
<body>
  <div class="print-bar">
    <button onclick="window.print()">In / Lưu PDF</button>
  </div>
  <div class="invoice">
    <div class="brand">
      <h2>${esc(propertyName)}</h2>
      ${propertyAddress != null ? '<p>${esc(propertyAddress)}</p>' : ''}
    </div>
    <h1>HÓA ĐƠN TIỀN PHÒNG</h1>
    <div class="meta">
      <div><span class="label">Phòng:</span> <strong>${esc(invoice.roomCode)}</strong></div>
      <div><span class="label">Kỳ:</span> <strong>$periodLabel</strong></div>
      ${tenantNames != null ? '<div><span class="label">Người thuê:</span> <strong>${esc(tenantNames)}</strong></div>' : ''}
      <div><span class="label">Trạng thái:</span> <span class="status">${esc(invoice.status.label)}</span></div>
      <div><span class="label">Ngày phát hành:</span> ${fmtDate(invoice.issueDate)}</div>
      <div><span class="label">Hạn thanh toán:</span> ${fmtDate(invoice.dueDate)}</div>
    </div>
    <table>
      <thead>
        <tr>
          <th>Nội dung</th>
          <th class="num">Số lượng</th>
          <th class="num">Đơn giá</th>
          <th class="num">Thành tiền</th>
        </tr>
      </thead>
      <tbody>
        $itemRows
        <tr class="subtotal-row">
          <td colspan="3">Cộng (kỳ này)</td>
          <td class="num">${formatCurrency(invoice.subtotal)}</td>
        </tr>
        $previousBalanceRow
        <tr class="total-row">
          <td colspan="3">TỔNG CỘNG</td>
          <td class="num">${formatCurrency(invoice.total)}</td>
        </tr>
        <tr>
          <td colspan="3">Đã thanh toán</td>
          <td class="num">${formatCurrency(invoice.paidAmount)}</td>
        </tr>
        <tr class="subtotal-row">
          <td colspan="3">Còn lại</td>
          <td class="num">${formatCurrency(invoice.remaining)}</td>
        </tr>
      </tbody>
    </table>
    ${buildPaymentBlockHtml(payment, roomCode: invoice.roomCode, period: periodLabel)}
    <div class="footer-note">Hóa đơn được tạo từ hệ thống Quản lý nhà trọ.</div>
  </div>
</body>
</html>
''';
}
