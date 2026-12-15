import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/push/push_subscription_info.dart';
import '../domain/tenant_portal_data.dart';
import '../domain/tenant_portal_extras.dart';

/// Authenticated portal. Every RPC checks the account's contract grants.
class TenantPortalRepository {
  TenantPortalRepository(this._client);

  final SupabaseClient _client;

  Future<List<Map<String, dynamic>>> myContracts() async {
    final rows = await _client.rpc('tenant_my_contracts');
    return (rows as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
  }

  Future<TenantPortalResult?> lookupContract(String contractId) async {
    final result = await _client
        .rpc('tenant_account_lookup', params: {'p_contract_id': contractId});
    if (result == null) return null;
    final json = Map<String, dynamic>.from(result as Map);
    try {
      json['meter_readings'] = await _client.rpc(
        'tenant_portal_meter_history',
        params: {'p_contract_id': contractId},
      );
    } on PostgrestException catch (error) {
      if (error.code != 'PGRST202' && error.code != '42883') rethrow;
      json['meter_history_limited'] = true;
    }
    return TenantPortalResult.fromJson(json);
  }

  Future<TenantPortalExtras> extras(String contractId) async {
    final result = await _client
        .rpc('tenant_portal_extras', params: {'p_contract_id': contractId});
    return result is Map
        ? TenantPortalExtras.fromJson(Map<String, dynamic>.from(result))
        : TenantPortalExtras.empty;
  }

  Future<void> requestRenewal(
      {required String contractId, required int months, String? note}) async {
    await _client.rpc('tenant_request_renewal', params: {
      'p_contract_id': contractId,
      'p_months': months,
      'p_note': note,
    });
  }

  Future<void> cancelRenewal(String requestId) async {
    await _client
        .rpc('tenant_cancel_renewal', params: {'p_request_id': requestId});
  }

  /// Registers the current authenticated user for an authorized contract.
  Future<({bool ok, String message})> subscribePush({
    required String contractId,
    required PushSubscriptionInfo info,
  }) async {
    final result = await _client.rpc(
      'tenant_account_subscribe_push',
      params: {
        'p_contract_id': contractId,
        'p_endpoint': info.endpoint,
        'p_p256dh': info.p256dh,
        'p_auth_key': info.authKey,
      },
    ) as Map<String, dynamic>;

    return (
      ok: result['ok'] as bool? ?? false,
      message:
          result['message'] as String? ?? 'Có lỗi xảy ra, vui lòng thử lại.',
    );
  }
}
