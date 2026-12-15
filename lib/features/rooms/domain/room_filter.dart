import '../../../core/utils/search_text.dart';
import 'room.dart';

/// Lọc + tìm kiếm danh sách phòng ở trang Quản lý phòng. Tách thành
/// hàm thuần (không phụ thuộc Flutter/Supabase) để test được trực
/// tiếp không cần dựng widget hay giả lập backend.
///
/// - [query]: so khớp không phân biệt hoa/thường trên mã phòng, tầng
///   (dạng số), và ghi chú.
/// - [status]: `null` = mọi trạng thái.
/// - [amenity]: `null` = mọi tiện nghi; khác `null` chỉ giữ phòng có
///   đúng tiện nghi đó (so khớp chính xác vì tiện nghi chọn từ danh
///   sách đóng [commonRoomAmenities], không gõ tự do).
List<Room> filterRooms(
  List<Room> rooms, {
  String query = '',
  RoomStatus? status,
  String? amenity,
}) {
  final normalizedQuery = normalizeSearchText(query);

  return rooms.where((room) {
    if (status != null && room.status != status) return false;
    if (amenity != null && !room.amenities.contains(amenity)) return false;
    if (normalizedQuery.isEmpty) return true;

    final haystack = [
      room.code,
      if (room.floor != null) 'tầng ${room.floor}',
      room.notes ?? '',
    ].join(' ').toLowerCase();

    return normalizeSearchText(haystack).contains(normalizedQuery);
  }).toList();
}
