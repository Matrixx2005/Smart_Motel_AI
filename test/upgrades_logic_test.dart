import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/billing/domain/meter_sheet.dart';
import 'package:quan_li_nha_tro/features/billing/domain/meter_type.dart';
import 'package:quan_li_nha_tro/features/billing/domain/property_rate.dart';
import 'package:quan_li_nha_tro/features/expenses/domain/expense.dart';
import 'package:quan_li_nha_tro/features/reports/data/xlsx_builder.dart';
import 'package:quan_li_nha_tro/features/reports/domain/profit_report.dart';

PropertyRate rate(MeterType t, int price, DateTime from, [String id = '']) =>
    PropertyRate(
        id: id,
        propertyId: 'p',
        meterType: t,
        unitPrice: price,
        effectiveFrom: from);

MeterUsage use(String room, int month, double? consumption,
        {MeterType type = MeterType.electricity}) =>
    MeterUsage(
        roomId: room,
        roomCode: room,
        type: type,
        period: DateTime(2026, month),
        endValue: 0,
        consumption: consumption);

/// Đọc các file trong zip "stored" và kiểm tra CRC từng file.
Map<String, String> unzip(Uint8List b) {
  final data = ByteData.sublistView(b);
  final out = <String, String>{};
  var i = 0;
  while (data.getUint32(i, Endian.little) == 0x04034b50) {
    expect(data.getUint16(i + 8, Endian.little), 0, reason: 'stored');
    final crc = data.getUint32(i + 14, Endian.little);
    final size = data.getUint32(i + 18, Endian.little);
    final nameLen = data.getUint16(i + 26, Endian.little);
    final name = utf8.decode(b.sublist(i + 30, i + 30 + nameLen));
    final body = b.sublist(i + 30 + nameLen, i + 30 + nameLen + size);
    var c = 0xFFFFFFFF;
    for (final byte in body) {
      c ^= byte;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
      }
    }
    expect((c ^ 0xFFFFFFFF) & 0xFFFFFFFF, crc, reason: name);
    out[name] = utf8.decode(body);
    i += 30 + nameLen + size;
  }
  expect(data.getUint32(i, Endian.little), 0x02014b50,
      reason: 'central directory follows');
  return out;
}

void main() {
  group('rate history', () {
    test('keeps the last save of each month and drops repeats', () {
      final dec = DateTime(2026, 12), jan = DateTime(2027, 1);
      final rows = [
        rate(MeterType.electricity, 3500, DateTime(2026, 1)),
        rate(MeterType.electricity, 4000, dec, 'a'),
        rate(MeterType.electricity, 3500, dec, 'b'),
        rate(MeterType.electricity, 3000, dec, 'c'),
        rate(MeterType.water, 15000, dec),
        rate(MeterType.electricity, 3000, jan),
        rate(MeterType.electricity, 3200, DateTime(2027, 2)),
      ];
      final h = rateHistory(rows, MeterType.electricity);
      expect(h.map((r) => r.unitPrice), [3200, 3000, 3500]);
      expect(h[1].id, 'c');
      expect(rateHistory(rows, MeterType.water).single.unitPrice, 15000);
    });
  });

  group('usage alerts', () {
    test('flags a doubling and a sudden zero, ignores small rooms', () {
      final usage = [
        for (final m in [8, 9, 10]) use('A1', m, 100),
        use('A1', 11, 230),
        for (final m in [8, 9, 10]) use('B1', m, 5),
        use('B1', 11, 15), // gấp 3 nhưng chỉ tăng 10 kWh
        for (final m in [9, 10]) use('C1', m, 80),
        use('C1', 11, 0),
        use('D1', 11, 500), // chưa có lịch sử
      ];
      final alerts =
          usageAlerts(usage, MeterType.electricity, DateTime(2026, 11));
      expect(alerts.map((a) => a.roomCode), ['A1', 'C1']);
      expect(alerts.first.message, 'Gấp 2,3 lần trung bình 3 tháng (100 kWh)');
      expect(alerts.last.message, contains('Không tiêu thụ'));
      expect(
          usageBaseline(usage, 'A1', MeterType.electricity, DateTime(2026, 11)),
          100);
      // Nước dùng ngưỡng m³.
      expect(usageAlert(9, 4, MeterType.water), isNotNull);
      expect(usageAlert(4, 2, MeterType.water), isNull);
      expect(usageAlert(null, 4, MeterType.water), isNull);
    });
  });

  group('profit report', () {
    test('months, occupancy and expense categories', () {
      Expense e(int month, ExpenseCategory c, int amount) => Expense(
          id: '$month$c',
          propertyId: 'p',
          category: c,
          description: 'x',
          amount: amount,
          expenseDate: DateTime(2026, month, 15));
      final r = buildProfitReport(
        to: DateTime(2026, 12, 20),
        months: 3,
        billed: {DateTime(2026, 11): 5000000, DateTime(2026, 12): 6000000},
        collected: {DateTime(2026, 11): 4000000, DateTime(2026, 12): 1000000},
        expenses: [
          e(9, ExpenseCategory.repair, 999), // ngoài khoảng
          e(11, ExpenseCategory.repair, 300000),
          e(12, ExpenseCategory.repair, 200000),
          e(12, ExpenseCategory.internet, 250000),
        ],
        contracts: [
          (roomId: 'A', start: DateTime(2026, 1, 1), end: null),
          (
            roomId: 'B',
            start: DateTime(2026, 11, 20),
            end: DateTime(2026, 12, 5)
          ),
          (
            roomId: 'C',
            start: DateTime(2026, 5, 1),
            end: DateTime(2026, 10, 31)
          ),
        ],
        totalRooms: 4,
      );
      expect(r.months.map((m) => m.month),
          [DateTime(2026, 10), DateTime(2026, 11), DateTime(2026, 12)]);
      expect(r.months.map((m) => m.occupiedRooms), [2, 2, 2]);
      expect(r.months.last.occupancy, 50);
      expect(r.months[1].profit, 3700000);
      expect(r.months.last.expense, 450000);
      expect(r.billed, 11000000);
      expect(r.profit, 5000000 - 750000);
      expect(r.expenseByCategory.map((e) => [e.key, e.value]), [
        [ExpenseCategory.repair, 500000],
        [ExpenseCategory.internet, 250000],
      ]);
    });
  });

  test('xlsx is a valid zip with escaped text and real numbers', () {
    final bytes = buildXlsx([
      const XlsxSheet('Lãi lỗ: tháng/năm', [
        ['Tháng', 'Đã thu (đ)'],
        ['T12/2026', 3000000],
        ['A & B <x>', null, 1.5],
      ]),
      const XlsxSheet('Lãi lỗ: tháng/năm', [
        ['x']
      ]),
    ]);
    final files = unzip(bytes);
    expect(
        files.keys,
        containsAll([
          '[Content_Types].xml',
          '_rels/.rels',
          'xl/workbook.xml',
          'xl/styles.xml',
          'xl/worksheets/sheet1.xml',
          'xl/worksheets/sheet2.xml',
        ]));
    final sheet = files['xl/worksheets/sheet1.xml']!;
    expect(sheet, contains('<c r="B2" s="2"><v>3000000</v></c>'));
    expect(sheet, contains('A &amp; B &lt;x&gt;'));
    expect(sheet, contains('<c r="C3" s="0"><v>1.5</v></c>'));
    expect(sheet, isNot(contains('r="B3"')));
    expect(sheet, contains('<t xml:space="preserve">Tháng</t>'));
    final wb = files['xl/workbook.xml']!;
    // Ký tự cấm trong tên trang bị thay; tên trùng được đánh số.
    expect(wb, contains('name="Lãi lỗ  tháng năm"'));
    expect(wb, contains('name="Lãi lỗ  tháng năm 2"'));
  });
}
