import 'meter_type.dart';

/// Một dòng đơn giá điện/nước theo m³ (bảng `property_rates`).
///
/// Bảng này được thiết kế kiểu "lịch sử giá" (append-only): mỗi lần
/// đổi giá, chèn thêm một dòng mới với `effective_from` = ngày áp
/// dụng, KHÔNG sửa dòng cũ — nhờ vậy hóa đơn các tháng trước vẫn tính
/// đúng theo giá tại thời điểm đó nếu sau này cần tính lại. "Giá hiện
/// tại" = dòng có `effective_from` gần nhất mà không vượt quá hôm nay
/// (xem `BillingRepository.fetchCurrentRate`).
class PropertyRate {
  const PropertyRate({
    required this.id,
    required this.propertyId,
    required this.meterType,
    required this.unitPrice,
    required this.effectiveFrom,
  });

  final String id;
  final String propertyId;
  final MeterType meterType;
  final int unitPrice;
  final DateTime effectiveFrom;

  factory PropertyRate.fromJson(Map<String, dynamic> json) {
    return PropertyRate(
      id: json['id'] as String,
      propertyId: json['property_id'] as String,
      meterType: MeterType.fromDb(json['meter_type'] as String),
      unitPrice: _asInt(json['unit_price']),
      effectiveFrom: DateTime.parse(json['effective_from'] as String),
    );
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.parse(value);
    return 0;
  }
}

/// Lịch sử giá dễ đọc cho một loại đồng hồ: mỗi kỳ áp dụng chỉ giữ mức lưu
/// sau cùng (giống cách tính hóa đơn), bỏ các lần lưu lại cùng một giá, xếp
/// kỳ mới nhất lên đầu.
///
/// [rows] phải theo thứ tự lưu: effective_from, created_at, id tăng dần.
List<PropertyRate> rateHistory(List<PropertyRate> rows, MeterType type) {
  final byPeriod = <DateTime, PropertyRate>{};
  for (final r in rows.where((r) => r.meterType == type)) {
    final key = DateTime(
        r.effectiveFrom.year, r.effectiveFrom.month, r.effectiveFrom.day);
    byPeriod.remove(key);
    byPeriod[key] = r;
  }
  final ordered = byPeriod.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  final out = <PropertyRate>[];
  for (final e in ordered) {
    if (out.isNotEmpty && out.last.unitPrice == e.value.unitPrice) continue;
    out.add(e.value);
  }
  return out.reversed.toList();
}
