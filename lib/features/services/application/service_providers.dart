import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../../properties/application/property_providers.dart';
import '../data/service_repository.dart';
import '../domain/contract_service.dart';
import '../domain/property_service.dart';

final serviceRepositoryProvider = Provider<ServiceRepository>((ref) {
  return ServiceRepository(ref.watch(supabaseClientProvider));
});

/// Toàn bộ dịch vụ (cả đã ngừng hoạt động) của nhà trọ đang chọn — dùng
/// cho trang quản lý danh mục dịch vụ. Sau khi thêm/sửa/xóa dịch vụ,
/// gọi `ref.invalidate(propertyServicesProvider)` để tải lại.
final propertyServicesProvider = FutureProvider<List<PropertyService>>((
  ref,
) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return [];
  return ref.watch(serviceRepositoryProvider).fetchServices(property.id);
});

/// Chỉ dịch vụ ĐANG hoạt động — dùng cho dropdown gán dịch vụ vào hợp
/// đồng, để không gán nhầm dịch vụ chủ nhà đã ngừng cung cấp.
final activePropertyServicesProvider = Provider<List<PropertyService>>((
  ref,
) {
  final all = ref.watch(propertyServicesProvider).valueOrNull ?? const [];
  return all.where((s) => s.isActive).toList();
});

/// Dịch vụ đã gán cho một hợp đồng cụ thể — key theo `contractId`. Sau
/// khi gán/bỏ dịch vụ, gọi
/// `ref.invalidate(contractServicesProvider(contractId))` để tải lại.
final contractServicesProvider =
    FutureProvider.family<List<ContractServiceView>, String>((
  ref,
  contractId,
) async {
  return ref.watch(serviceRepositoryProvider).fetchContractServices(contractId);
});
