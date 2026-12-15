/// Metadata một ảnh phòng (bảng `room_photos`). File ảnh thật nằm
/// trong Storage bucket riêng tư `room-photos`, đường dẫn
/// `{room_id}/{timestamp}.{ext}` — xem `database/room_photos_and_amenities.sql`.
///
/// [signedUrl] KHÔNG lưu trong database — bucket riêng tư nên mỗi lần
/// hiển thị phải tạo URL ký có hạn (`RoomRepository.fetchPhotos` tự
/// làm việc này), gán lại vào object này để UI dùng trực tiếp với
/// `Image.network`.
class RoomPhoto {
  const RoomPhoto({
    required this.id,
    required this.roomId,
    required this.storagePath,
    required this.sortOrder,
    required this.createdAt,
    this.signedUrl,
  });

  final String id;
  final String roomId;
  final String storagePath;
  final int sortOrder;
  final DateTime createdAt;
  final String? signedUrl;

  RoomPhoto copyWith({String? signedUrl}) => RoomPhoto(
        id: id,
        roomId: roomId,
        storagePath: storagePath,
        sortOrder: sortOrder,
        createdAt: createdAt,
        signedUrl: signedUrl ?? this.signedUrl,
      );

  factory RoomPhoto.fromJson(Map<String, dynamic> json) {
    return RoomPhoto(
      id: json['id'] as String,
      roomId: json['room_id'] as String,
      storagePath: json['storage_path'] as String,
      sortOrder: _asInt(json['sort_order']),
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.parse(value);
    return 0;
  }
}
