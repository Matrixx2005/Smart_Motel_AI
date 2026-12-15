import 'meter_type.dart';

/// Một chỉ số điện/nước đã ghi cho một phòng trong một kỳ (tháng)
/// (bảng `meter_readings`). `(room_id, meter_type, period_month)` là
/// duy nhất trong database — ghi đè chỉ số của cùng phòng/loại/tháng
/// sẽ cập nhật dòng cũ thay vì tạo dòng mới (xem
/// `BillingRepository.saveMeterReading`, dùng `.upsert()`).
class MeterReading {
  const MeterReading({
    required this.id,
    required this.roomId,
    required this.meterType,
    required this.periodMonth,
    required this.readingValue,
  });

  final String id;
  final String roomId;
  final MeterType meterType;
  final DateTime periodMonth;
  final double readingValue;

  factory MeterReading.fromJson(Map<String, dynamic> json) {
    return MeterReading(
      id: json['id'] as String,
      roomId: json['room_id'] as String,
      meterType: MeterType.fromDb(json['meter_type'] as String),
      periodMonth: DateTime.parse(json['period_month'] as String),
      readingValue: (json['reading_value'] as num).toDouble(),
    );
  }
}
