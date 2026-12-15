import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../../properties/application/property_providers.dart';

/// Yêu cầu gia hạn đang chờ do người thuê gửi.
class RenewalRequestInfo {
  const RenewalRequestInfo({required this.id, required this.months, this.note});
  final String id;
  final int months;
  final String? note;
}

/// Yêu cầu gia hạn đang chờ của nhà trọ đang chọn, theo mã hợp đồng.
final renewalRequestsProvider =
    FutureProvider.autoDispose<Map<String, RenewalRequestInfo>>((ref) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return const {};
  final rows = await ref.watch(supabaseClientProvider).rpc(
      'management_renewal_requests',
      params: {'p_property_id': property.id});
  return {
    for (final row
        in (rows as List).map((r) => Map<String, dynamic>.from(r as Map)))
      row['contract_id'] as String: RenewalRequestInfo(
        id: row['id'] as String,
        months: (row['months'] as num).toInt(),
        note: row['note'] as String?,
      ),
  };
});

Future<void> resolveRenewalRequest(WidgetRef ref,
    {required String requestId,
    required bool approve,
    String? response}) async {
  await ref
      .read(supabaseClientProvider)
      .rpc('management_resolve_renewal', params: {
    'p_request_id': requestId,
    'p_approve': approve,
    'p_response': response,
  });
  ref.invalidate(renewalRequestsProvider);
}
