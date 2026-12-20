import 'package:flutter/services.dart';

final _moneyNoise = RegExp(r'[\s.,_]|vnđ|vnd|đồng|đ|d', caseSensitive: false);
final _digits = RegExp(r'^\d+$');

/// Đọc số tiền người dùng gõ theo thói quen Việt Nam: "3500", "3.500",
/// "3,500", "1 500 000 đ", "3.500đ" đều ra 3500 / 1500000.
///
/// Trả về `null` khi để trống hoặc có ký tự lạ (chữ, dấu âm, số lẻ như
/// "3500.5" vẫn bị coi là 35005 nên KHÔNG dùng cho số thập phân — chỉ số
/// tiền nguyên đồng).
int? parseMoney(String? text) {
  if (text == null) return null;
  final cleaned = text.trim().replaceAll(_moneyNoise, '');
  if (cleaned.isEmpty || !_digits.hasMatch(cleaned)) return null;
  // Tối đa 15 chữ số: vẫn nằm trong bigint và tránh tràn số khi gõ nhầm.
  if (cleaned.length > 15) return null;
  return int.parse(cleaned);
}

/// Hiển thị số tiền trong ô nhập: "1.500.000" (không kèm "đ").
String formatMoneyInput(int? value) {
  if (value == null) return '';
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final fromEnd = digits.length - i;
    buffer.write(digits[i]);
    if (fromEnd > 1 && fromEnd % 3 == 1) buffer.write('.');
  }
  return buffer.toString();
}

/// Ô nhập tiền: chỉ nhận chữ số và tự chèn dấu chấm ngăn cách hàng nghìn
/// khi gõ, giữ con trỏ đúng sau chữ số vừa gõ.
class MoneyInputFormatter extends TextInputFormatter {
  const MoneyInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final text = newValue.text;
    final cursor = newValue.selection.baseOffset.clamp(0, text.length);
    // Số chữ số đứng trước con trỏ, để đặt lại con trỏ sau khi định dạng.
    var digitsBefore = 0;
    for (var i = 0; i < cursor; i++) {
      if (_isDigit(text.codeUnitAt(i))) digitsBefore++;
    }
    final digits = String.fromCharCodes(text.codeUnits.where(_isDigit));
    if (digits.isEmpty) {
      return const TextEditingValue(
          selection: TextSelection.collapsed(offset: 0));
    }
    final trimmed = digits.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    if (trimmed.length > 15) return oldValue;
    digitsBefore -= digits.length - trimmed.length;
    if (digitsBefore < 0) digitsBefore = 0;
    final formatted = formatMoneyInput(int.parse(trimmed));
    var offset = 0, seen = 0;
    while (offset < formatted.length && seen < digitsBefore) {
      if (_isDigit(formatted.codeUnitAt(offset))) seen++;
      offset++;
    }
    return TextEditingValue(
        text: formatted, selection: TextSelection.collapsed(offset: offset));
  }

  static bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
}
