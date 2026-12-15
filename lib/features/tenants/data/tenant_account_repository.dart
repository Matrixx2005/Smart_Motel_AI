import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/utils/user_error.dart';

class TenantAccountRepository {
  TenantAccountRepository(this.client);
  final SupabaseClient client;
  Future<List<Map<String, dynamic>>> listAccounts(String contractId) async {
    final result = await client.rpc('tenant_accounts_for_contract',
        params: {'p_contract_id': contractId});
    return (result as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  Future<String> changeAccount(
      {required String contractId,
      required String tenantId,
      required String action,
      required String password}) async {
    if (action == 'revoke') {
      await client.rpc('tenant_account_revoke',
          params: {'p_contract_id': contractId, 'p_tenant_id': tenantId});
      return 'Đã thu hồi quyền vào phòng này.';
    }
    if (action != 'grant' && action != 'reset') {
      throw ArgumentError('Invalid account action');
    }
    try {
      final result = await client.functions.invoke('tenant-accounts', body: {
        'contract_id': contractId,
        'tenant_id': tenantId,
        'password': password,
        'action': action,
      });
      final data = result.data;
      if (data is! Map || data['ok'] != true) {
        throw StateError(userErrorMessage(data is Map ? data['error'] : null));
      }
      if (action == 'reset') return 'Đã đặt lại mật khẩu.';
      return switch (data['created']) {
        true =>
          'Đã tạo tài khoản và cấp quyền vào phòng. Người thuê có thể dùng số điện thoại và mật khẩu vừa đặt.',
        false =>
          'Đã cấp quyền vào phòng. Người thuê tiếp tục dùng mật khẩu hiện tại.',
        _ => 'Đã cấp quyền vào phòng.',
      };
    } on FunctionException catch (error) {
      if (error.status == 404) {
        throw StateError(
            'Chưa thể cấp tài khoản vì dịch vụ chưa sẵn sàng. Vui lòng liên hệ hỗ trợ.');
      }
      rethrow;
    }
  }
}
