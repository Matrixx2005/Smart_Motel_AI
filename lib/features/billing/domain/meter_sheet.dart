import 'meter_type.dart';

double? _num(Object? v) => switch (v) {
      num n => n.toDouble(),
      String s => double.tryParse(s),
      _ => null,
    };

DateTime? _day(Object? v) => v is String ? DateTime.tryParse(v) : null;

/// Định dạng chỉ số gọn: 120 thay vì 120.0, 12.5 giữ nguyên.
String formatMeter(double? value) {
  if (value == null) return '—';
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

/// Lần chỉnh sửa gần nhất của một chỉ số đã lưu.
class MeterEditNote {
  const MeterEditNote(
      {required this.reason, required this.by, required this.at});
  final String reason, by;
  final DateTime at;

  static MeterEditNote? fromJson(Object? json) {
    if (json is! Map) return null;
    return MeterEditNote(
      reason: json['reason'] as String? ?? '',
      by: json['by'] as String? ?? '',
      at: (_day(json['created_at']) ?? DateTime(1970)).toLocal(),
    );
  }
}

/// Một đồng hồ (điện hoặc nước) của một phòng trong kỳ đang nhập.
class MeterSheetCell {
  const MeterSheetCell({
    required this.type,
    this.currentValue,
    this.manualStart,
    this.previousValue,
    this.previousPeriod,
    this.editCount = 0,
    this.lastEdit,
  });

  final MeterType type;

  /// Số cuối kỳ đã lưu.
  final double? currentValue;

  /// Số đầu kỳ nhập tay (phòng mới, thay đồng hồ). `null` = tự lấy số trước.
  final double? manualStart;

  /// Số cuối của lần ghi gần nhất trước kỳ, và kỳ của lần ghi đó.
  final double? previousValue;
  final DateTime? previousPeriod;

  /// Số lần chỉ số này đã được chỉnh sửa sau khi lưu, và lần gần nhất.
  final int editCount;
  final MeterEditNote? lastEdit;

  /// Số đầu thực tế dùng để tính tiền.
  double? get start => manualStart ?? previousValue;

  double? get consumption {
    final s = start, e = currentValue;
    return s == null || e == null ? null : e - s;
  }

  factory MeterSheetCell.fromJson(Map<String, dynamic> json) => MeterSheetCell(
        type: MeterType.fromDb(json['meter_type'] as String),
        currentValue: _num(json['current_value']),
        manualStart: _num(json['start_value']),
        previousValue: _num(json['previous_value']),
        previousPeriod: _day(json['previous_period']),
        editCount: _num(json['correction_count'])?.round() ?? 0,
        lastEdit: MeterEditNote.fromJson(json['last_correction']),
      );
}

/// Một phòng trong bảng nhập chỉ số (`meter_entry_sheet`).
class MeterSheetRow {
  const MeterSheetRow({
    required this.roomId,
    required this.roomCode,
    required this.meters,
    this.floor,
    this.hasContract = true,
    this.locked = false,
  });

  final String roomId;
  final String roomCode;
  final int? floor;
  final bool hasContract;

  /// Đã phát hành hóa đơn kỳ này: chỉ số được khóa để giữ bằng chứng.
  final bool locked;
  final Map<MeterType, MeterSheetCell> meters;

  MeterSheetCell cell(MeterType type) =>
      meters[type] ?? MeterSheetCell(type: type);

  factory MeterSheetRow.fromJson(Map<String, dynamic> json) {
    final cells = [
      for (final m in json['meters'] as List? ?? const [])
        MeterSheetCell.fromJson(Map<String, dynamic>.from(m as Map)),
    ];
    return MeterSheetRow(
      roomId: json['room_id'] as String,
      roomCode: json['room_code'] as String,
      floor: (json['floor'] as num?)?.toInt(),
      hasContract: json['has_contract'] != false,
      locked: json['locked'] == true,
      meters: {for (final c in cells) c.type: c},
    );
  }
}

/// Tiêu thụ của một phòng, một loại đồng hồ, trong một tháng
/// (`meter_usage_report`).
class MeterUsage {
  const MeterUsage({
    required this.roomId,
    required this.roomCode,
    required this.type,
    required this.period,
    required this.endValue,
    this.startValue,
    this.consumption,
    this.unitPrice,
    this.amount,
  });

  final String roomId;
  final String roomCode;
  final MeterType type;
  final DateTime period;
  final double endValue;
  final double? startValue;
  final double? consumption;
  final int? unitPrice;
  final int? amount;

  factory MeterUsage.fromJson(Map<String, dynamic> json) => MeterUsage(
        roomId: json['room_id'] as String,
        roomCode: json['room_code'] as String,
        type: MeterType.fromDb(json['meter_type'] as String),
        period: DateTime.parse(json['period_month'] as String),
        endValue: _num(json['end_value']) ?? 0,
        startValue: _num(json['start_value']),
        consumption: _num(json['consumption']),
        unitPrice: _num(json['unit_price'])?.round(),
        amount: _num(json['amount'])?.round(),
      );
}

/// Tổng hợp của một tháng cho cả nhà trọ.
class MonthlyMeterTotal {
  const MonthlyMeterTotal(this.period, this.consumption, this.amount,
      {this.rooms = 0});
  final DateTime period;
  final double consumption;
  final int amount;
  final int rooms;
}

/// Gộp tiêu thụ theo tháng cho cả trọ, đủ mọi tháng trong khoảng (tháng không
/// có số liệu = 0) để biểu đồ không bị hụt cột.
List<MonthlyMeterTotal> monthlyTotals(
    List<MeterUsage> usage, MeterType type, DateTime from, DateTime to) {
  final months = <DateTime>[];
  for (var m = DateTime(from.year, from.month);
      !m.isAfter(DateTime(to.year, to.month));
      m = DateTime(m.year, m.month + 1)) {
    months.add(m);
  }
  return [
    for (final m in months)
      () {
        final rows = usage.where((u) =>
            u.type == type &&
            u.period.year == m.year &&
            u.period.month == m.month &&
            u.consumption != null);
        return MonthlyMeterTotal(
          m,
          rows.fold(0.0, (s, u) => s + u.consumption!),
          rows.fold(0, (s, u) => s + (u.amount ?? 0)),
          rooms: rows.length,
        );
      }(),
  ];
}

/// Mức tăng tối thiểu (theo đơn vị đồng hồ) mới đáng báo, để phòng dùng ít
/// (ví dụ 5 → 11 kWh) không bị báo nhầm.
double usageAlertMinimum(MeterType type) =>
    type == MeterType.electricity ? 30 : 3;

/// Trung bình tiêu thụ của phòng trong tối đa 3 tháng liền trước [period]
/// (chỉ tính tháng có số liệu). `null` khi chưa có tháng nào.
double? usageBaseline(
    List<MeterUsage> usage, String roomId, MeterType type, DateTime period) {
  final start = DateTime(period.year, period.month - 3);
  final end = DateTime(period.year, period.month);
  final values = [
    for (final u in usage)
      if (u.roomId == roomId &&
          u.type == type &&
          u.consumption != null &&
          !u.period.isBefore(start) &&
          u.period.isBefore(end))
        u.consumption!,
  ];
  if (values.isEmpty) return null;
  return values.reduce((a, b) => a + b) / values.length;
}

/// Lý do cần kiểm tra lại một chỉ số, hoặc `null` nếu bình thường:
/// tăng từ gấp đôi trung bình 3 tháng trước, hoặc bỗng không tiêu thụ.
String? usageAlert(double? consumption, double? baseline, MeterType type) {
  if (consumption == null || baseline == null) return null;
  final min = usageAlertMinimum(type);
  final avg = '${formatMeter((baseline * 10).round() / 10)} ${type.unit}';
  if (baseline > 0 &&
      consumption >= baseline * 2 &&
      consumption - baseline >= min) {
    return 'Gấp ${(consumption / baseline).toStringAsFixed(1).replaceAll('.', ',')} '
        'lần trung bình 3 tháng ($avg)';
  }
  if (consumption == 0 && baseline >= min) {
    return 'Không tiêu thụ, trong khi trung bình 3 tháng là $avg';
  }
  return null;
}

/// Một phòng có lượng tiêu thụ bất thường trong tháng.
class UsageAlert {
  const UsageAlert(
      {required this.roomId,
      required this.roomCode,
      required this.consumption,
      required this.baseline,
      required this.message});
  final String roomId, roomCode, message;
  final double consumption, baseline;
}

/// Các phòng cần kiểm tra trong tháng [period], phòng tăng mạnh nhất trước.
List<UsageAlert> usageAlerts(
    List<MeterUsage> usage, MeterType type, DateTime period) {
  final out = <UsageAlert>[];
  for (final u in usage) {
    if (u.type != type ||
        u.period.year != period.year ||
        u.period.month != period.month) {
      continue;
    }
    final base = usageBaseline(usage, u.roomId, type, period);
    final message = usageAlert(u.consumption, base, type);
    if (message == null) continue;
    out.add(UsageAlert(
        roomId: u.roomId,
        roomCode: u.roomCode,
        consumption: u.consumption!,
        baseline: base!,
        message: message));
  }
  out.sort((a, b) => (b.consumption - b.baseline)
      .abs()
      .compareTo((a.consumption - a.baseline).abs()));
  return out;
}

// ---------------------------------------------------------------------------
// Tính bảng nhập và thống kê ngay trên máy, dùng khi máy chủ chưa có hàm
// `meter_entry_sheet`/`meter_usage_report`. Cùng quy ước với phía máy chủ:
// số đầu = số đầu nhập tay, nếu không thì số cuối của lần ghi gần nhất trước kỳ.
// ---------------------------------------------------------------------------

/// Một dòng `meter_readings` thô.
class RawMeterReading {
  const RawMeterReading({
    required this.roomId,
    required this.type,
    required this.period,
    required this.value,
    this.start,
  });
  final String roomId;
  final MeterType type;
  final DateTime period;
  final double value;
  final double? start;

  factory RawMeterReading.fromJson(Map<String, dynamic> json) =>
      RawMeterReading(
        roomId: json['room_id'] as String,
        type: MeterType.fromDb(json['meter_type'] as String),
        period: DateTime.parse(json['period_month'] as String),
        value: _num(json['reading_value']) ?? 0,
        start: _num(json['start_value']),
      );
}

bool _sameMonth(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month;

List<MeterSheetRow> buildMeterSheet({
  required DateTime period,
  required List<({String id, String code, int? floor})> rooms,
  required Set<String> roomsWithContract,
  required Set<String> lockedRooms,
  required List<RawMeterReading> readings,
}) {
  final month = DateTime(period.year, period.month);
  final result = <MeterSheetRow>[];
  for (final room in rooms) {
    final mine = readings.where((r) => r.roomId == room.id).toList();
    final hasCurrent = mine.any((r) => _sameMonth(r.period, month));
    if (!roomsWithContract.contains(room.id) && !hasCurrent) continue;
    final cells = <MeterType, MeterSheetCell>{};
    for (final type in MeterType.values) {
      final ofType = mine.where((r) => r.type == type).toList()
        ..sort((a, b) => b.period.compareTo(a.period));
      final current =
          ofType.where((r) => _sameMonth(r.period, month)).firstOrNull;
      final previous =
          ofType.where((r) => r.period.isBefore(month)).firstOrNull;
      cells[type] = MeterSheetCell(
        type: type,
        currentValue: current?.value,
        manualStart: current?.start,
        previousValue: previous?.value,
        previousPeriod: previous?.period,
      );
    }
    result.add(MeterSheetRow(
      roomId: room.id,
      roomCode: room.code,
      floor: room.floor,
      hasContract: roomsWithContract.contains(room.id),
      locked: lockedRooms.contains(room.id),
      meters: cells,
    ));
  }
  result.sort((a, b) {
    final f = (a.floor ?? 1 << 30).compareTo(b.floor ?? 1 << 30);
    return f != 0 ? f : a.roomCode.compareTo(b.roomCode);
  });
  return result;
}

/// [rates]: đơn giá theo loại, xếp theo thời điểm tạo tăng dần. Nhiều giá
/// cùng ngày hiệu lực thì giá tạo sau cùng thắng (giống máy chủ).
List<MeterUsage> buildMeterUsage({
  required DateTime from,
  required DateTime to,
  required Map<String, String> roomCodes,
  required List<RawMeterReading> readings,
  required List<({MeterType type, int price, DateTime effectiveFrom})> rates,
}) {
  final start = DateTime(from.year, from.month);
  final end = DateTime(to.year, to.month);
  int? priceAt(MeterType type, DateTime period) {
    ({MeterType type, int price, DateTime effectiveFrom})? best;
    for (final r in rates) {
      if (r.type != type || r.effectiveFrom.isAfter(period)) continue;
      if (best == null || !r.effectiveFrom.isBefore(best.effectiveFrom)) {
        best = r;
      }
    }
    return best?.price;
  }

  final groups = <String, List<RawMeterReading>>{};
  for (final r in readings) {
    if (!roomCodes.containsKey(r.roomId) || r.period.isAfter(end)) continue;
    groups.putIfAbsent('${r.roomId}/${r.type.dbValue}', () => []).add(r);
  }
  final out = <MeterUsage>[];
  for (final list in groups.values) {
    list.sort((a, b) => a.period.compareTo(b.period));
    for (var i = 0; i < list.length; i++) {
      final r = list[i];
      if (r.period.isBefore(start)) continue;
      final s = r.start ?? (i > 0 ? list[i - 1].value : null);
      final used = s == null ? null : r.value - s;
      final price = priceAt(r.type, r.period);
      out.add(MeterUsage(
        roomId: r.roomId,
        roomCode: roomCodes[r.roomId]!,
        type: r.type,
        period: r.period,
        endValue: r.value,
        startValue: s,
        consumption: used,
        unitPrice: price,
        amount: used == null || price == null ? null : (used * price).round(),
      ));
    }
  }
  out.sort((a, b) {
    final p = a.period.compareTo(b.period);
    return p != 0 ? p : a.roomCode.compareTo(b.roomCode);
  });
  return out;
}
