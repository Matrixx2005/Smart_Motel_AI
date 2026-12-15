import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../data/multi_property_repository.dart';
import '../domain/property_summary.dart';
import 'property_providers.dart';

final multiPropertyRepositoryProvider =
    Provider<MultiPropertyRepository>((ref) {
  return MultiPropertyRepository(ref.watch(supabaseClientProvider));
});

/// Số liệu tổng hợp tháng này của TẤT CẢ nhà trọ người dùng quản lý —
/// dùng cho mục "Tổng hợp nhiều nhà trọ" (`PropertiesPage`) và bảng so
/// sánh ở trang Báo cáo. Chỉ fetch khi có từ 2 nhà trọ trở lên (1 nhà
/// trọ thì dashboard chính đã đủ, không cần tổng hợp thêm) — trang gọi
/// provider này tự kiểm tra `myPropertiesProvider.length > 1` trước.
final allPropertySummariesProvider =
    FutureProvider<List<PropertySummary>>((ref) async {
  final properties = await ref.watch(myPropertiesProvider.future);
  if (properties.isEmpty) return [];
  return ref.watch(multiPropertyRepositoryProvider).fetchSummaries(properties);
});
