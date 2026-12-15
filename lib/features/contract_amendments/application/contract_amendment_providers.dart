import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../data/contract_amendment_repository.dart';
import '../domain/contract_amendment.dart';

final contractAmendmentRepositoryProvider =
    Provider<ContractAmendmentRepository>((ref) {
  return ContractAmendmentRepository(ref.watch(supabaseClientProvider));
});

/// Lịch sử phụ lục của MỘT hợp đồng — dùng cho dialog "Phụ lục hợp
/// đồng" ở tab Hợp đồng. Sau khi thêm/xóa, gọi
/// `ref.invalidate(contractAmendmentsProvider(contractId))`.
final contractAmendmentsProvider =
    FutureProvider.family<List<ContractAmendment>, String>(
        (ref, contractId) async {
  return ref
      .watch(contractAmendmentRepositoryProvider)
      .fetchAmendments(contractId);
});
