import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../data/contract_template_repository.dart';
import '../domain/contract_template.dart';

final contractTemplateRepositoryProvider =
    Provider<ContractTemplateRepository>((ref) {
  return ContractTemplateRepository(ref.watch(supabaseClientProvider));
});

/// Mẫu hợp đồng của MỘT nhà trọ (hoặc `null` nếu chưa soạn mẫu riêng
/// — UI dùng [defaultContractTemplateContent] khi đó). Sau khi lưu,
/// gọi `ref.invalidate(contractTemplateProvider(propertyId))`.
final contractTemplateProvider =
    FutureProvider.family<ContractTemplate?, String>((ref, propertyId) async {
  return ref
      .watch(contractTemplateRepositoryProvider)
      .fetchTemplate(propertyId);
});
