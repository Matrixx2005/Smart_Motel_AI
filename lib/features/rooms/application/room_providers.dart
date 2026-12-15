import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../../properties/application/property_providers.dart';
import '../data/room_repository.dart';
import '../domain/room.dart';
import '../domain/room_photo.dart';

final roomRepositoryProvider = Provider<RoomRepository>((ref) {
  return RoomRepository(ref.watch(supabaseClientProvider));
});

/// Danh sách phòng của nhà trọ đang chọn. Rỗng nếu chưa có nhà trọ.
/// Sau khi thêm/sửa/xóa phòng, gọi `ref.invalidate(roomsProvider)` để
/// load lại — các màn hình khác (dashboard) dùng chung provider này
/// nên cũng tự cập nhật theo.
final roomsProvider = FutureProvider<List<Room>>((ref) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return [];
  return ref.watch(roomRepositoryProvider).fetchRooms(property.id);
});

/// Ảnh của một phòng cụ thể (kèm URL ký có hạn, xem
/// `RoomRepository.fetchPhotos`). Sau khi thêm/xóa/đặt ảnh đại diện,
/// gọi `ref.invalidate(roomPhotosProvider(roomId))` để tải lại.
final roomPhotosProvider =
    FutureProvider.family<List<RoomPhoto>, String>((ref, roomId) async {
  return ref.watch(roomRepositoryProvider).fetchPhotos(roomId);
});

/// Ảnh đại diện (ảnh đầu tiên) của mỗi phòng, dùng để hiển thị ảnh
/// thu nhỏ ở danh sách phòng mà không cần mở từng dialog quản lý ảnh.
/// `null` nếu phòng chưa có ảnh nào.
final roomCoverPhotoProvider =
    FutureProvider.family<RoomPhoto?, String>((ref, roomId) async {
  final photos = await ref.watch(roomPhotosProvider(roomId).future);
  return photos.isEmpty ? null : photos.first;
});
