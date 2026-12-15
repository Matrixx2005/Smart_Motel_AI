import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../../properties/application/property_providers.dart';
import '../data/maintenance_repository.dart';
import '../domain/maintenance_task.dart';

final maintenanceRepositoryProvider = Provider<MaintenanceRepository>((ref) {
  return MaintenanceRepository(ref.watch(supabaseClientProvider));
});

/// Toàn bộ việc bảo trì của nhà trọ đang chọn — dùng cho trang Bảo
/// trì. Sau khi thêm/sửa/xóa/đánh dấu hoàn thành, gọi
/// `ref.invalidate(maintenanceTasksProvider)` để tải lại.
final maintenanceTasksProvider =
    FutureProvider<List<MaintenanceTask>>((ref) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return [];
  return ref.watch(maintenanceRepositoryProvider).fetchTasks(property.id);
});

/// Số việc bảo trì QUÁ HẠN (còn `pending` và hạn đã qua) — dùng cho
/// chỉ báo nhỏ ở Dashboard/sidebar để chủ nhà trọ biết cần xử lý ngay.
final overdueMaintenanceCountProvider = Provider<int>((ref) {
  final tasks = ref.watch(maintenanceTasksProvider).valueOrNull ?? const [];
  final today = DateTime.now();
  return tasks.where((t) => t.isOverdue(today)).length;
});
