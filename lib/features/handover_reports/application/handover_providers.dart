import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../data/handover_repository.dart';
import '../domain/handover_report.dart';

final handoverRepositoryProvider = Provider<HandoverRepository>((ref) {
  return HandoverRepository(ref.watch(supabaseClientProvider));
});

/// Danh sách biên bản bàn giao của MỘT hợp đồng — dùng cho dialog
/// "Biên bản bàn giao" ở tab Hợp đồng. Sau khi tạo/ký/xóa, gọi
/// `ref.invalidate(handoverReportsProvider(contractId))`.
final handoverReportsProvider =
    FutureProvider.family<List<HandoverReport>, String>(
        (ref, contractId) async {
  return ref.watch(handoverRepositoryProvider).fetchReports(contractId);
});
