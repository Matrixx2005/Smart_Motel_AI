import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/core/utils/money_input.dart';

TextEditingValue _type(String before, String after, {int? cursor}) =>
    const MoneyInputFormatter().formatEditUpdate(
      TextEditingValue(
          text: before,
          selection: TextSelection.collapsed(offset: before.length)),
      TextEditingValue(
          text: after,
          selection: TextSelection.collapsed(offset: cursor ?? after.length)),
    );

void main() {
  group('parseMoney', () {
    test('đọc các kiểu gõ tiền quen thuộc', () {
      expect(parseMoney('3500'), 3500);
      expect(parseMoney('3.500'), 3500);
      expect(parseMoney('3,500'), 3500);
      expect(parseMoney(' 1 500 000 đ '), 1500000);
      expect(parseMoney('3.500đ'), 3500);
      expect(parseMoney('20.000 VND'), 20000);
      expect(parseMoney('0'), 0);
    });

    test('từ chối ô trống, số âm, chữ và số quá dài', () {
      expect(parseMoney(null), isNull);
      expect(parseMoney(''), isNull);
      expect(parseMoney('  '), isNull);
      expect(parseMoney('-1000'), isNull);
      expect(parseMoney('ba nghìn'), isNull);
      expect(parseMoney('1' * 16), isNull);
    });
  });

  test('formatMoneyInput chèn dấu chấm hàng nghìn', () {
    expect(formatMoneyInput(null), '');
    expect(formatMoneyInput(0), '0');
    expect(formatMoneyInput(999), '999');
    expect(formatMoneyInput(3500), '3.500');
    expect(formatMoneyInput(1500000), '1.500.000');
  });

  group('MoneyInputFormatter', () {
    test('định dạng khi gõ và bỏ ký tự lạ', () {
      final v = _type('350', '3500');
      expect(v.text, '3.500');
      expect(v.selection.baseOffset, 5);
      expect(_type('', '-1').text, '1');
      expect(_type('', 'abc').text, '');
      expect(_type('', '007').text, '7');
    });

    test('3 triệu gõ kiểu nào cũng nhận: 3000000, 3.000.000, 3,000,000', () {
      for (final input in ['3000000', '3.000.000', '3,000,000']) {
        // Dán cả chuỗi.
        expect(_type('', input).text, '3.000.000', reason: input);
        // Gõ từng phím.
        var value = const TextEditingValue();
        for (final ch in input.split('')) {
          final next = value.text + ch;
          value = const MoneyInputFormatter().formatEditUpdate(
              value,
              TextEditingValue(
                  text: next,
                  selection: TextSelection.collapsed(offset: next.length)));
        }
        expect(value.text, '3.000.000', reason: input);
        expect(parseMoney(value.text), 3000000, reason: input);
        expect(parseMoney(input), 3000000, reason: input);
      }
    });

    test('giữ con trỏ sau chữ số vừa gõ ở giữa', () {
      // "3.500" → chèn "1" sau số 3 → "31.500"
      final v = _type('3.500', '31.500', cursor: 2);
      expect(v.text, '31.500');
      expect(v.text.substring(0, v.selection.baseOffset), '31');
    });

    test('không cho gõ quá 15 chữ số', () {
      final full = formatMoneyInput(int.parse('9' * 15));
      final v = const MoneyInputFormatter().formatEditUpdate(
        TextEditingValue(text: full),
        TextEditingValue(text: '${full}9'),
      );
      expect(v.text, full);
    });
  });
}
