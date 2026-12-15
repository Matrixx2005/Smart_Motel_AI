import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/contract.dart';
import '../domain/contract_expiry.dart';

/// Thao tác dữ liệu cho bảng `contracts` và `contract_tenants`.
///
/// `contracts.room_id` không có cột `property_id` trực tiếp, nên muốn
/// lọc "hợp đồng của nhà trọ X" phải join qua `rooms` — dùng
/// `rooms!inner(...)` để PostgREST cho phép `.eq('rooms.property_id', ...)`
/// lọc trên bảng được nối (nếu không có `!inner`, PostgREST sẽ bỏ qua
/// điều kiện lọc trên bảng lồng).
class ContractRepository {
  ContractRepository(this._client);

  final SupabaseClient _client;

  static const _selectWithJoins =
      '*, rooms!inner(code, property_id), contract_tenants(is_representative, tenant_id, moved_out_at, tenants(full_name, phone, deleted_at))';

  Future<List<ContractView>> fetchContracts(String propertyId) async {
    final contracts = <ContractView>[];
    for (var offset = 0;;) {
      final rows = await _client
          .from('contracts')
          .select(_selectWithJoins)
          .eq('rooms.property_id', propertyId)
          .order('created_at', ascending: false)
          .order('id')
          .range(offset, offset + 299);
      if (rows.isEmpty) break;
      contracts.addAll(rows.map(ContractView.fromJson));
      offset += rows.length;
    }
    return contracts;
  }

  /// Tạo hợp đồng và gắn người đại diện trong cùng giao dịch.
  Future<String> createContract({
    required String roomId,
    required String tenantId,
    required DateTime startDate,
    DateTime? endDate,
    required int monthlyRent,
    required int depositAmount,
    int? billingDay,
  }) async {
    final dateError = contractEndDateError(endDate, startDate);
    if (dateError != null) throw ContractValidationException(dateError);
    if (monthlyRent < 0 || depositAmount < 0) {
      throw const ContractValidationException(
        'Tiền thuê và tiền cọc phải từ 0 trở lên.',
      );
    }
    final id = await _client.rpc('create_contract_with_tenant', params: {
      'p_room_id': roomId,
      'p_tenant_id': tenantId,
      'p_start_date': _dateOnly(startDate),
      'p_end_date': endDate == null ? null : _dateOnly(endDate),
      'p_monthly_rent': monthlyRent,
      'p_deposit_amount': depositAmount,
      'p_billing_day': billingDay,
    });
    return id as String;
  }

  Future<String> saveContract({
    required String requestId,
    required String propertyId,
    required String roomId,
    required DateTime startDate,
    required int monthlyRent,
    required int depositAmount,
    String? tenantId,
    String? newTenantName,
    String? newTenantPhone,
    DateTime? endDate,
    int? billingDay,
  }) async {
    try {
      final id = await _client.rpc('management_create_contract', params: {
        'p_request_id': requestId,
        'p_property_id': propertyId,
        'p_room_id': roomId,
        'p_tenant_id': tenantId,
        'p_full_name': newTenantName,
        'p_phone': newTenantPhone,
        'p_start_date': _dateOnly(startDate),
        'p_end_date': endDate == null ? null : _dateOnly(endDate),
        'p_monthly_rent': monthlyRent,
        'p_deposit_amount': depositAmount,
        'p_billing_day': billingDay,
      });
      return id as String;
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST202' || error.code == '42883') {
        throw const ContractValidationException(
          'Chưa thể tạo hợp đồng lúc này. Vui lòng liên hệ quản trị viên.',
        );
      }
      rethrow;
    }
  }

  /// Thêm một người thuê nữa (không phải đại diện) vào hợp đồng đã có.
  Future<void> addTenantToContract({
    required String contractId,
    required String tenantId,
    required DateTime movedInAt,
    bool isRepresentative = false,
  }) async {
    await _client.from('contract_tenants').insert({
      'contract_id': contractId,
      'tenant_id': tenantId,
      'is_representative': isRepresentative,
      'moved_in_at': _dateOnly(movedInAt),
    });
  }

  /// Kết thúc hợp đồng: gán `status = 'ended'` và `ended_at`. Trigger
  /// `trg_sync_room_status` tự chuyển phòng về `available`.
  ///
  /// Sau khi kết thúc, mọi người còn đang ở được ghi ngày chuyển ra và bị thu
  /// hồi quyền tài khoản của hợp đồng này. Quyền truy cập vốn đã bị chặn khi
  /// hợp đồng hết hiệu lực nên bước dọn dẹp không được làm hỏng việc kết thúc.
  /// Trả về `false` nếu dọn dẹp chưa hoàn tất để giao diện báo cho người dùng.
  Future<bool> endContract({
    required String contractId,
    required DateTime endedAt,
  }) async {
    await _client
        .from('contracts')
        .update({'status': 'ended', 'ended_at': _dateOnly(endedAt)}).eq(
            'id', contractId);
    try {
      final moved = await _client
          .from('contract_tenants')
          .update({'moved_out_at': _dateOnly(endedAt)})
          .eq('contract_id', contractId)
          .isFilter('moved_out_at', null)
          .select('tenant_id');
      var complete = true;
      for (final row in moved as List) {
        final tenantId = (row as Map)['tenant_id'];
        if (tenantId is! String) continue;
        try {
          await _client.rpc('tenant_account_revoke',
              params: {'p_contract_id': contractId, 'p_tenant_id': tenantId});
        } catch (_) {
          complete = false;
        }
      }
      return complete;
    } catch (_) {
      return false;
    }
  }

  /// Gia hạn hợp đồng còn hiệu lực. Không ghi status, ended_at hay phòng.
  /// Kiểm tra lại dữ liệu mới nhất và hạn cũ để tránh ghi đè một lần gia hạn
  /// hoặc kết thúc hợp đồng vừa được thực hiện ở cửa sổ khác.
  Future<void> renewContract({
    required String contractId,
    required DateTime endDate,
    int? monthlyRent,
  }) async {
    if (monthlyRent != null && monthlyRent < 0) {
      throw const ContractValidationException('Tiền thuê phải từ 0 trở lên.');
    }
    final current = await _client
        .from('contracts')
        .select('start_date, end_date, status')
        .eq('id', contractId)
        .maybeSingle();
    if (current == null || current['status'] != 'active') {
      throw const ContractValidationException(
        'Hợp đồng không còn hiệu lực hoặc bạn không có quyền gia hạn.',
      );
    }
    final oldEndDate = current['end_date'] as String?;
    final dateError = contractRenewalDateError(
      endDate: endDate,
      startDate: DateTime.parse(current['start_date'] as String),
      currentEndDate: oldEndDate == null ? null : DateTime.parse(oldEndDate),
      today: DateTime.now(),
    );
    if (dateError != null) throw ContractValidationException(dateError);
    final update = _client
        .from('contracts')
        .update({
          'end_date': _dateOnly(endDate),
          if (monthlyRent != null) 'monthly_rent': monthlyRent,
        })
        .eq('id', contractId)
        .eq('status', 'active');
    final unchanged = oldEndDate == null
        ? update.filter('end_date', 'is', null)
        : update.eq('end_date', oldEndDate);
    final rows = await unchanged.select('id');
    if (rows.isEmpty) {
      throw const ContractValidationException(
        'Hợp đồng đã thay đổi hoặc bạn không có quyền cập nhật. '
        'Hãy tải lại danh sách rồi thử lại.',
      );
    }
  }

  /// The management client may submit only a landlord signature.
  /// Identity, immutability and signing time are enforced by the database.
  Future<void> signContract({
    required String contractId,
    String? tenantSignature,
    String? landlordSignature,
  }) async {
    if (tenantSignature != null || landlordSignature == null) {
      throw const ContractValidationException(
          'Tài khoản quản lý chỉ được ký bên cho thuê.');
    }
    await _client.rpc('management_sign_landlord', params: {
      'p_contract_id': contractId,
      'p_signature': landlordSignature,
    });
  }

  static String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}
