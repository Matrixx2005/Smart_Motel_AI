/// Tình trạng một tài sản (cột `condition`, enum Postgres
/// `room_asset_condition` — xem `database/room_assets.sql`).
enum RoomAssetCondition {
  newItem('new', 'Mới'),
  good('good', 'Tốt'),
  worn('worn', 'Cũ, còn dùng được'),
  damaged('damaged', 'Hư hỏng'),
  missing('missing', 'Mất/thiếu');

  const RoomAssetCondition(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static RoomAssetCondition fromDb(String value) {
    return RoomAssetCondition.values.firstWhere(
      (c) => c.dbValue == value,
      orElse: () => RoomAssetCondition.good,
    );
  }
}

/// Một tài sản/nội thất của phòng (bảng `room_assets`) — ví dụ
/// "Máy lạnh Daikin 1 chiều", "Giường gỗ 1m6". Dùng để kiểm kê lúc
/// người thuê dọn vào, đối chiếu lúc dọn ra, và theo dõi giá trị ước
/// tính để tính đền bù nếu hư hỏng/mất.
class RoomAsset {
  const RoomAsset({
    required this.id,
    required this.roomId,
    required this.name,
    required this.quantity,
    required this.condition,
    this.estimatedValue,
    this.notes,
  });

  final String id;
  final String roomId;
  final String name;
  final int quantity;
  final int? estimatedValue;
  final RoomAssetCondition condition;
  final String? notes;

  factory RoomAsset.fromJson(Map<String, dynamic> json) {
    return RoomAsset(
      id: json['id'] as String,
      roomId: json['room_id'] as String,
      name: json['name'] as String,
      quantity: _asInt(json['quantity']) == 0 ? 1 : _asInt(json['quantity']),
      estimatedValue: json['estimated_value'] == null
          ? null
          : _asInt(json['estimated_value']),
      condition:
          RoomAssetCondition.fromDb(json['condition'] as String? ?? 'good'),
      notes: json['notes'] as String?,
    );
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.parse(value);
    return 0;
  }
}
