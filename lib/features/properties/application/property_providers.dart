import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../../auth/application/auth_providers.dart';
import '../data/property_repository.dart';
import '../data/property_selection_storage.dart';
import '../domain/property.dart';

final propertyRepositoryProvider = Provider<PropertyRepository>((ref) {
  return PropertyRepository(ref.watch(supabaseClientProvider));
});

/// Toàn bộ nhà trọ của người dùng hiện tại. Tự load lại khi người dùng
/// đổi (đăng nhập tài khoản khác) nhờ phụ thuộc vào [currentUserProvider].
/// Sau khi tạo nhà trọ mới, gọi `ref.invalidate(myPropertiesProvider)`
/// để provider này fetch lại.
final myPropertiesProvider = FutureProvider<List<Property>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  return ref.watch(propertyRepositoryProvider).fetchMyProperties();
});

/// ID nhà trọ người dùng đang chọn để làm việc — hỗ trợ "Vận hành
/// nhiều nhà trọ" (chuyển đổi qua lại giữa các nhà trọ mà cùng một
/// tài khoản quản lý). Khởi tạo từ `localStorage` (web — xem
/// `property_selection_storage.dart`) để giữ lựa chọn qua lần tải lại
/// trang; `null` nghĩa là "chưa chọn, dùng nhà trọ đầu tiên" (xem
/// [currentPropertyProvider]). Đặt giá trị qua
/// `ref.read(selectedPropertyIdProvider.notifier).state = propertyId`
/// — tự ghi xuống `localStorage` nhờ lắng nghe ở [currentPropertyProvider]
/// không khả thi (không có side-effect trong Provider đọc), nên dùng
/// `PropertySwitcher`/trang Nhà trọ gọi `selectProperty` thay vì set
/// trực tiếp state để đảm bảo luôn ghi kèm localStorage.
final selectedPropertyIdProvider = StateProvider<String?>((ref) {
  return readSelectedPropertyId();
});

/// Đổi nhà trọ đang chọn — LUÔN dùng hàm này (thay vì set
/// `selectedPropertyIdProvider` trực tiếp) để lựa chọn được lưu lại
/// qua lần tải lại trang.
void selectProperty(WidgetRef ref, String? propertyId) {
  ref.read(selectedPropertyIdProvider.notifier).state = propertyId;
  writeSelectedPropertyId(propertyId);
}

/// Nhà trọ "đang chọn" để hiển thị trên dashboard và các trang khác —
/// theo [selectedPropertyIdProvider] nếu id đó còn khớp với một nhà
/// trọ của người dùng, ngược lại (chưa chọn, hoặc nhà trọ đã chọn
/// không còn thuộc danh sách — ví dụ bị gỡ quyền) rơi về nhà trọ đầu
/// tiên trong danh sách (theo thứ tự tạo).
final currentPropertyProvider = Provider<Property?>((ref) {
  final propertiesAsync = ref.watch(myPropertiesProvider);
  final properties = propertiesAsync.valueOrNull ?? const [];
  if (properties.isEmpty) return null;

  final selectedId = ref.watch(selectedPropertyIdProvider);
  if (selectedId != null) {
    for (final p in properties) {
      if (p.id == selectedId) return p;
    }
    // A newly created property may not yet be in the previous response.
    if (propertiesAsync.isLoading) return null;
  }
  return properties.first;
});
