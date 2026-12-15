import 'dart:convert';
import 'dart:typed_data';

/// Thông tin chuyển khoản do chủ trọ nhập, hiện trên hóa đơn của người thuê.
class PaymentInfo {
  const PaymentInfo({
    this.bankName,
    this.accountNumber,
    this.accountHolder,
    this.transferNote,
    this.qrImage,
  });

  final String? bankName;
  final String? accountNumber;
  final String? accountHolder;
  final String? transferNote;

  /// Data URL `data:image/png;base64,...` của ảnh QR.
  final String? qrImage;

  static String? _text(Object? v) {
    final s = v is String ? v.trim() : '';
    return s.isEmpty ? null : s;
  }

  factory PaymentInfo.fromJson(Map<String, dynamic>? json) => PaymentInfo(
        bankName: _text(json?['bank_name']),
        accountNumber: _text(json?['account_number']),
        accountHolder: _text(json?['account_holder']),
        transferNote: _text(json?['transfer_note']),
        qrImage: _text(json?['qr_image']),
      );

  bool get isEmpty =>
      bankName == null &&
      accountNumber == null &&
      accountHolder == null &&
      transferNote == null &&
      qrImage == null;

  /// Ảnh QR đã giải mã; `null` nếu không có hoặc dữ liệu hỏng.
  Uint8List? get qrBytes {
    final data = qrImage;
    if (data == null) return null;
    final comma = data.indexOf(',');
    if (comma < 0) return null;
    try {
      return base64Decode(data.substring(comma + 1));
    } catch (_) {
      return null;
    }
  }

  /// Nội dung chuyển khoản gợi ý: thay `{room}` và `{period}` trong ghi chú.
  String? transferContent({required String roomCode, required String period}) {
    final note = transferNote;
    if (note == null) return null;
    return note.replaceAll('{room}', roomCode).replaceAll('{period}', period);
  }
}

String _esc(String input) => input
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// Khối HTML "Thông tin thanh toán" (kèm ảnh QR) chèn vào hóa đơn in.
/// Trả về chuỗi rỗng nếu chưa có thông tin nào.
String buildPaymentBlockHtml(PaymentInfo? info,
    {required String roomCode, required String period}) {
  if (info == null || info.isEmpty) return '';
  final content = info.transferContent(roomCode: roomCode, period: period);
  final rows = <String>[
    if (info.bankName != null)
      '<div><span class="label">Ngân hàng:</span> <strong>${_esc(info.bankName!)}</strong></div>',
    if (info.accountNumber != null)
      '<div><span class="label">Số tài khoản:</span> <strong>${_esc(info.accountNumber!)}</strong></div>',
    if (info.accountHolder != null)
      '<div><span class="label">Chủ tài khoản:</span> <strong>${_esc(info.accountHolder!)}</strong></div>',
    if (content != null)
      '<div><span class="label">Nội dung chuyển khoản:</span> <strong>${_esc(content)}</strong></div>',
  ].join();
  final qr = info.qrImage != null && info.qrBytes != null
      ? '<div class="pay-qr"><img src="${_esc(info.qrImage!)}" alt="QR thanh toán" /><div>Quét mã để thanh toán</div></div>'
      : '';
  return '''
    <div class="pay-box">
      <div class="pay-info"><h3>Thông tin thanh toán</h3>$rows</div>
      $qr
    </div>''';
}
