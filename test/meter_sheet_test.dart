import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/billing/domain/meter_sheet.dart';
import 'package:quan_li_nha_tro/features/billing/domain/meter_type.dart';

RawMeterReading r(String room, int month, double value,
        {double? start, MeterType type = MeterType.electricity}) =>
    RawMeterReading(
        roomId: room,
        type: type,
        period: DateTime(2026, month),
        value: value,
        start: start);

void main() {
  final rooms = [
    (id: 'a', code: 'A1', floor: 1),
    (id: 'b', code: 'B1', floor: 2),
    (id: 'x', code: 'X1', floor: 1),
  ];

  test('sheet chains the latest earlier reading, even across a gap', () {
    final sheet = buildMeterSheet(
      period: DateTime(2026, 12),
      rooms: rooms,
      roomsWithContract: {'a', 'b'},
      lockedRooms: {'b'},
      readings: [
        r('a', 9, 100),
        r('a', 10, 120),
        r('a', 12, 150),
        r('b', 12, 9, start: 2)
      ],
    );
    expect(sheet.map((s) => s.roomCode), ['A1', 'B1']);
    final a = sheet.first.cell(MeterType.electricity);
    expect(a.previousValue, 120);
    expect(a.previousPeriod, DateTime(2026, 10));
    expect(a.consumption, 30);
    final b = sheet.last;
    expect(b.locked, isTrue);
    expect(b.cell(MeterType.electricity).start, 2);
    expect(b.cell(MeterType.electricity).consumption, 7);
    expect(b.cell(MeterType.water).previousValue, isNull);
  });

  test('usage uses the rate in force for each month and manual starts', () {
    final usage = buildMeterUsage(
      from: DateTime(2026, 11),
      to: DateTime(2026, 12),
      roomCodes: {'a': 'A1'},
      readings: [r('a', 9, 100), r('a', 11, 140), r('a', 12, 5, start: 0)],
      rates: [
        (
          type: MeterType.electricity,
          price: 3000,
          effectiveFrom: DateTime(2026)
        ),
        (
          type: MeterType.electricity,
          price: 4000,
          effectiveFrom: DateTime(2026, 12)
        ),
      ],
    );
    expect(usage.map((u) => u.consumption), [40, 5]);
    expect(usage.map((u) => u.amount), [120000, 20000]);
    final totals = monthlyTotals(
        usage, MeterType.electricity, DateTime(2026, 10), DateTime(2026, 12));
    expect(totals.map((t) => t.consumption), [0, 40, 5]);
  });
}
