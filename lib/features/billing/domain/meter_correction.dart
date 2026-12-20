import 'meter_type.dart';

double? _num(Object? v) => switch (v) {
      num n => n.toDouble(),
      String s => double.tryParse(s),
      _ => null,
    };

int _int(Object? v) => switch (v) {
      num n => n.round(),
      String s => num.tryParse(s)?.round() ?? 0,
      _ => 0,
    };

DateTime _day(Object? v) =>
    (v is String ? DateTime.tryParse(v) : null) ?? DateTime(1970);

/// Ảnh hưởng của một lần sửa chỉ số tới MỘT hóa đơn.
class MeterCorrectionInvoice {
  const MeterCorrectionInvoice({
    required this.invoiceId,
    required this.periodMonth,
    required this.unitPrice,
    required this.oldQuantity,
    required this.newQuantity,
    required this.oldTotal,
    required this.newTotal,
    required this.paidAmount,
  });

  final String invoiceId;
  final DateTime periodMonth;
  final int unitPrice;
  final double oldQuantity, newQuantity;
  final int oldTotal, newTotal, paidAmount;

  int get difference => newTotal - oldTotal;

  /// Số còn phải thu sau khi sửa (không âm).
  int get remaining => newTotal - paidAmount < 0 ? 0 : newTotal - paidAmount;

  factory MeterCorrectionInvoice.fromJson(Map<String, dynamic> json) =>
      MeterCorrectionInvoice(
        invoiceId: json['invoice_id'] as String,
        periodMonth: _day(json['period_month']),
        unitPrice: _int(json['unit_price']),
        oldQuantity: _num(json['old_quantity']) ?? 0,
        newQuantity: _num(json['new_quantity']) ?? 0,
        oldTotal: _int(json['old_total']),
        newTotal: _int(json['new_total']),
        paidAmount: _int(json['paid_amount']),
      );
}

/// Kết quả `correct_meter_reading`: xem trước (applied = false) hoặc đã lưu.
class MeterCorrectionResult {
  const MeterCorrectionResult({
    required this.type,
    required this.periodMonth,
    required this.oldStart,
    required this.oldEnd,
    required this.newStart,
    required this.newEnd,
    required this.manualStart,
    required this.invoices,
    required this.applied,
  });

  final MeterType type;
  final DateTime periodMonth;
  final double? oldStart;
  final double oldEnd, newStart, newEnd;
  final bool manualStart, applied;
  final List<MeterCorrectionInvoice> invoices;

  double? get oldConsumption => oldStart == null ? null : oldEnd - oldStart!;
  double get newConsumption => newEnd - newStart;

  factory MeterCorrectionResult.fromJson(Map<String, dynamic> json) =>
      MeterCorrectionResult(
        type: MeterType.fromDb(json['meter_type'] as String),
        periodMonth: _day(json['period_month']),
        oldStart: _num(json['old_start']),
        oldEnd: _num(json['old_end']) ?? 0,
        newStart: _num(json['new_start']) ?? 0,
        newEnd: _num(json['new_end']) ?? 0,
        manualStart: json['manual_start'] == true,
        applied: json['applied'] == true,
        invoices: [
          for (final i in (json['invoices'] as List? ?? const []))
            MeterCorrectionInvoice.fromJson(
                Map<String, dynamic>.from(i as Map)),
        ],
      );
}

/// Một lần sửa chỉ số đã lưu trong nhật ký.
class MeterCorrectionEntry {
  const MeterCorrectionEntry({
    required this.periodMonth,
    required this.oldStart,
    required this.oldEnd,
    required this.newStart,
    required this.newEnd,
    required this.reason,
    required this.createdAt,
    required this.correctedBy,
  });

  final DateTime periodMonth, createdAt;
  final double? oldStart, newStart;
  final double oldEnd, newEnd;
  final String reason, correctedBy;

  factory MeterCorrectionEntry.fromJson(Map<String, dynamic> json) =>
      MeterCorrectionEntry(
        periodMonth: _day(json['period_month']),
        oldStart: _num(json['old_start']),
        oldEnd: _num(json['old_end']) ?? 0,
        newStart: _num(json['new_start']),
        newEnd: _num(json['new_end']) ?? 0,
        reason: json['reason'] as String? ?? '',
        createdAt: _day(json['created_at']).toLocal(),
        correctedBy: json['corrected_by_name'] as String? ?? 'Chủ trọ',
      );
}

/// Một dòng tiền điện/nước đổi đơn giá khi tính lại hóa đơn.
class RepriceLine {
  const RepriceLine(
      {required this.type,
      required this.quantity,
      required this.oldPrice,
      required this.newPrice});
  final MeterType type;
  final double quantity;
  final int oldPrice, newPrice;

  factory RepriceLine.fromJson(Map<String, dynamic> json) => RepriceLine(
        type: MeterType.fromDb(json['item_type'] as String),
        quantity: _num(json['quantity']) ?? 0,
        oldPrice: _int(json['old_price']),
        newPrice: _int(json['new_price']),
      );
}

/// Một hóa đơn đang tính theo đơn giá cũ (`reprice_meter_invoices`).
class RepriceInvoice {
  const RepriceInvoice({
    required this.invoiceId,
    required this.roomCode,
    required this.periodMonth,
    required this.oldTotal,
    required this.newTotal,
    required this.paidAmount,
    required this.blocked,
    required this.lines,
  });

  final String invoiceId, roomCode;
  final DateTime periodMonth;
  final int oldTotal, newTotal, paidAmount;

  /// Tổng mới thấp hơn số đã thu: không tính lại được.
  final bool blocked;
  final List<RepriceLine> lines;

  int get difference => newTotal - oldTotal;

  factory RepriceInvoice.fromJson(Map<String, dynamic> json) => RepriceInvoice(
        invoiceId: json['invoice_id'] as String,
        roomCode: json['room_code'] as String? ?? '',
        periodMonth: _day(json['period_month']),
        oldTotal: _int(json['old_total']),
        newTotal: _int(json['new_total']),
        paidAmount: _int(json['paid_amount']),
        blocked: json['blocked'] == true,
        lines: [
          for (final l in (json['lines'] as List? ?? const []))
            RepriceLine.fromJson(Map<String, dynamic>.from(l as Map)),
        ],
      );
}

/// Một dòng tiền điện/nước sẽ được thêm vào hóa đơn đang thiếu.
class MissingMeterLine {
  const MissingMeterLine(
      {required this.type,
      required this.start,
      required this.end,
      required this.quantity,
      required this.unitPrice,
      required this.amount});
  final MeterType type;
  final double start, end, quantity;
  final int unitPrice, amount;

  factory MissingMeterLine.fromJson(Map<String, dynamic> json) =>
      MissingMeterLine(
        type: MeterType.fromDb(json['item_type'] as String),
        start: _num(json['start']) ?? 0,
        end: _num(json['end']) ?? 0,
        quantity: _num(json['quantity']) ?? 0,
        unitPrice: _int(json['unit_price']),
        amount: _int(json['amount']),
      );
}

/// Hóa đơn đã lập có chỉ số đồng hồ nhưng chưa có dòng tiền điện/nước.
class MissingMeterInvoice {
  const MissingMeterInvoice({
    required this.invoiceId,
    required this.roomCode,
    required this.periodMonth,
    required this.oldTotal,
    required this.newTotal,
    required this.paidAmount,
    required this.lines,
    this.problem,
  });

  final String invoiceId, roomCode;
  final DateTime periodMonth;
  final int oldTotal, newTotal, paidAmount;
  final List<MissingMeterLine> lines;

  /// Lý do chưa tính được (thiếu số đầu kỳ, chưa cài đơn giá...).
  final String? problem;

  factory MissingMeterInvoice.fromJson(Map<String, dynamic> json) =>
      MissingMeterInvoice(
        invoiceId: json['invoice_id'] as String,
        roomCode: json['room_code'] as String? ?? '',
        periodMonth: _day(json['period_month']),
        oldTotal: _int(json['old_total']),
        newTotal: _int(json['new_total']),
        paidAmount: _int(json['paid_amount']),
        problem: json['problem'] as String?,
        lines: [
          for (final l in (json['lines'] as List? ?? const []))
            MissingMeterLine.fromJson(Map<String, dynamic>.from(l as Map)),
        ],
      );
}
