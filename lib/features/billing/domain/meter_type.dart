/// Loại đồng hồ — khớp với enum `meter_type` trong Postgres. Dùng
/// chung cho cả `property_rates` (đơn giá) và `meter_readings` (chỉ số
/// đã ghi).
enum MeterType {
  electricity('electricity', 'Điện', 'kWh'),
  water('water', 'Nước', 'm³');

  const MeterType(this.dbValue, this.label, this.unit);

  final String dbValue;
  final String label;
  final String unit;

  static MeterType fromDb(String value) {
    return MeterType.values.firstWhere(
      (m) => m.dbValue == value,
      orElse: () => MeterType.electricity,
    );
  }
}
