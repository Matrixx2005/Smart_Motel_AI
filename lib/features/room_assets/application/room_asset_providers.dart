import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../data/room_asset_repository.dart';
import '../domain/room_asset.dart';

final roomAssetRepositoryProvider = Provider<RoomAssetRepository>((ref) {
  return RoomAssetRepository(ref.watch(supabaseClientProvider));
});

/// Tài sản của MỘT phòng cụ thể — dùng cho dialog "Tài sản phòng" ở
/// trang Phòng (xem `RoomAssetsDialog`). Sau khi thêm/sửa/xóa, gọi
/// `ref.invalidate(roomAssetsProvider(roomId))` để tải lại.
final roomAssetsProvider =
    FutureProvider.family<List<RoomAsset>, String>((ref, roomId) async {
  return ref.watch(roomAssetRepositoryProvider).fetchAssets(roomId);
});
