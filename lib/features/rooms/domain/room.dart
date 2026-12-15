/// Trạng thái phòng. Khớp với enum `room_status` trong Postgres.
///
/// LƯU Ý: `occupied` (đang thuê) nên được SUY RA từ việc có hợp đồng
/// (`contracts`) đang `active` gắn với phòng hay không, chứ không phải
/// do người dùng tự chọn tay — tránh sai lệch giữa trạng thái hiển thị
/// và hợp đồng thật. Vì tính năng hợp đồng chưa được xây, UI chỉnh sửa
/// phòng (xem `rooms_page.dart`) hiện CHỈ cho chọn `available` hoặc
/// `maintenance`; giá trị `occupied` chỉ hiển thị (đọc), chưa thể set
/// tay. Khi xây tính năng hợp đồng, cần thêm trigger hoặc logic tự
/// cập nhật `rooms.status` khi hợp đồng được tạo/kết thúc.
enum RoomStatus {
  available('available', 'Trống'),
  occupied('occupied', 'Đang thuê'),
  maintenance('maintenance', 'Đang sửa');

  const RoomStatus(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static RoomStatus fromDb(String value) {
    return RoomStatus.values.firstWhere(
      (status) => status.dbValue == value,
      orElse: () => RoomStatus.available,
    );
  }
}

/// Danh sách tiện nghi cố định để chọn khi thêm/sửa phòng. Cố tình
/// dùng danh sách đóng (thay vì cho gõ tự do) để lọc theo tiện nghi ở
/// trang danh sách luôn khớp chính xác — gõ tự do dễ sinh ra nhiều
/// biến thể của cùng một tiện nghi ("Điều hoà" vs "Điều hòa" vs "máy
/// lạnh") khiến bộ lọc không gom đúng nhóm.
const List<String> commonRoomAmenities = [
  'Điều hòa',
  'Nóng lạnh',
  'Wifi',
  'Giường',
  'Tủ lạnh',
  'Máy giặt',
  'Bếp',
  'Gác xép',
  'Ban công',
  'Cửa sổ',
  'Chỗ để xe',
  'Thang máy',
];

/// Model ứng với một dòng trong bảng `rooms`.
class Room {
  const Room({
    required this.id,
    required this.propertyId,
    required this.code,
    required this.baseRent,
    required this.status,
    required this.createdAt,
    this.floor,
    this.areaM2,
    this.notes,
    this.amenities = const [],
  });

  final String id;
  final String propertyId;
  final String code;
  final int? floor;
  final double? areaM2;
  final int baseRent;
  final RoomStatus status;
  final String? notes;
  final DateTime createdAt;

  /// Tiện nghi của phòng — tập con của [commonRoomAmenities]. Lưu dạng
  /// `text[]` bên Postgres (cột `rooms.amenities`), không cần bảng
  /// tra cứu riêng vì danh sách tiện nghi hiện cố định trong app.
  final List<String> amenities;

  factory Room.fromJson(Map<String, dynamic> json) {
    return Room(
      id: json['id'] as String,
      propertyId: json['property_id'] as String,
      code: json['code'] as String,
      floor: json['floor'] as int?,
      areaM2: (json['area_m2'] as num?)?.toDouble(),
      baseRent: _asInt(json['base_rent']),
      status: RoomStatus.fromDb(json['status'] as String),
      notes: json['notes'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      amenities: (json['amenities'] as List<dynamic>? ?? const [])
          .map((e) => e as String)
          .toList(),
    );
  }

  /// `base_rent` là kiểu `bigint` bên Postgres — PostgREST có thể trả
  /// về dưới dạng số hoặc chuỗi tùy giá trị, nên parse an toàn cả hai
  /// trường hợp thay vì ép kiểu `as int` trực tiếp (dễ crash).
  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.parse(value);
    return 0;
  }
}
