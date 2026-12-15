import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/contract_expiry.dart';
import '../domain/tenant.dart';

/// Thao tác dữ liệu cho bảng `tenants`.
///
/// Bảng này có cột `deleted_at` (xóa mềm) — KHÔNG dùng `.delete()` thật
/// sự, vì `tenants.id` được tham chiếu bởi `contract_tenants.tenant_id`
/// (lịch sử hợp đồng cần giữ lại tên người thuê cũ dù họ đã rời đi).
/// Thay vào đó, "xóa" chỉ gán `deleted_at = now()`, và mọi truy vấn
/// danh sách đều lọc `deleted_at is null`.
class TenantRepository {
  TenantRepository(this._client);

  final SupabaseClient _client;

  Future<List<Tenant>> fetchTenants(String propertyId,
      {bool unassigned = false}) async {
    final tenants = <Tenant>[];
    for (var offset = 0;;) {
      final rows = await _registryCall('management_tenants', {
        'p_property_id': propertyId,
        'p_offset': offset,
        'p_limit': 300,
        'p_unassigned': unassigned,
      }) as List;
      if (rows.isEmpty) break;
      tenants.addAll(rows.map(
          (row) => Tenant.fromJson(Map<String, dynamic>.from(row as Map))));
      offset += rows.length;
    }
    return tenants;
  }

  Future<void> assignTenant(String propertyId, String tenantId) async {
    await _registryCall('management_assign_tenant', {
      'p_property_id': propertyId,
      'p_tenant_id': tenantId,
    });
  }

  Future<Tenant> createTenant({
    required String propertyId,
    required String fullName,
    String? phone,
    String? idNumberLast4,
    String? hometown,
    String? note,
  }) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Chưa đăng nhập, không thể thêm người thuê.');
    }

    final result = await _registryCall('management_create_tenant', {
      'p_property_id': propertyId,
      'p_full_name': fullName,
      'p_phone': phone,
      'p_id_last4': idNumberLast4,
      'p_hometown': hometown,
      'p_note': note,
    });
    final row = result is List && result.length == 1 ? result.single : result;
    if (row is! Map) {
      throw StateError(
          'Chưa xác nhận được kết quả lưu. Hãy tải lại danh sách người thuê trước khi thử lại.');
    }
    return Tenant.fromJson(Map<String, dynamic>.from(row));
  }

  Future<dynamic> _registryCall(
      String function, Map<String, dynamic> params) async {
    try {
      return await _client.rpc(function, params: params);
    } on PostgrestException catch (error) {
      if (const {'PGRST202', '42883', '42P01'}.contains(error.code)) {
        throw StateError(
          'Chưa thể sử dụng hồ sơ theo nhà. Vui lòng liên hệ quản trị viên.',
        );
      }
      rethrow;
    }
  }

  Future<void> updateTenant({
    required String tenantId,
    required String fullName,
    String? phone,
    String? idNumberLast4,
    String? hometown,
    String? note,
  }) async {
    await _client.from('tenants').update({
      'full_name': fullName,
      'phone': phone,
      'id_number_last4': idNumberLast4,
      'hometown': hometown,
      'note': note,
    }).eq('id', tenantId);
  }

  /// Xóa mềm: chỉ gán `deleted_at`, không xóa dòng thật trong bảng.
  Future<void> softDeleteTenant(String tenantId) async {
    // Không cho xóa người đang ở trong hợp đồng còn hiệu lực: hồ sơ bị xóa sẽ
    // làm hợp đồng, hóa đơn và tài khoản đăng nhập của họ không còn hoạt động.
    final active = await _client
        .from('contract_tenants')
        .select('contract_id, contracts!inner(status)')
        .eq('tenant_id', tenantId)
        .isFilter('moved_out_at', null)
        .eq('contracts.status', 'active')
        .limit(1);
    if ((active as List).isNotEmpty) {
      throw const ContractValidationException(
          'Người này đang ở trong hợp đồng còn hiệu lực. Hãy kết thúc hợp đồng hoặc chuyển người này ra trước khi xóa.');
    }
    await _client
        .from('tenants')
        .update({'deleted_at': DateTime.now().toUtc().toIso8601String()}).eq(
            'id', tenantId);
  }
}
