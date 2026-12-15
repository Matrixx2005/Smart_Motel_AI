import '../../../core/utils/user_error.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../domain/tenant_request.dart';
import '../domain/request_evidence.dart';
export '../domain/request_evidence.dart' show TenantRequestValidationException;

const requestPhotosBucket = 'tenant-request-photos';

class TenantRequestsRepository {
  TenantRequestsRepository(this._client);
  final SupabaseClient _client;

  Future<TenantRequestPage> fetchRequests(
    String propertyId, {
    TenantRequestQuery query = const TenantRequestQuery(),
  }) async {
    final result = await _client.rpc(
      'tenant_requests_list',
      params: {
        'p_property_id': propertyId,
        'p_status': query.status?.dbValue,
        'p_category': query.category?.dbValue,
        'p_search': query.search.trim(),
        'p_offset': query.page * TenantRequestQuery.pageSize,
        'p_limit': TenantRequestQuery.pageSize,
      },
    );
    return TenantRequestPage.fromJson(Map<String, dynamic>.from(result as Map));
  }

  Future<TenantRequestCounts> fetchCounts(String propertyId) async {
    final result = await _client.rpc(
      'tenant_request_counts',
      params: {'p_property_id': propertyId},
    );
    return TenantRequestCounts.fromJson(
      Map<String, dynamic>.from(result as Map),
    );
  }

  Future<void> updateStatus({
    required String requestId,
    required DateTime expectedUpdatedAt,
    required TenantRequestStatus status,
  }) async {
    if (status == TenantRequestStatus.new_) {
      throw const TenantRequestValidationException(
        'Dùng Mở lại để đưa yêu cầu về Đang xử lý.',
      );
    }
    await _client.rpc(
      'tenant_request_update',
      params: {
        'p_request_id': requestId,
        'p_expected_updated_at': expectedUpdatedAt.toUtc().toIso8601String(),
        'p_status': status.dbValue,
      },
    );
  }

  Future<void> updateReply({
    required String requestId,
    required DateTime expectedUpdatedAt,
    required String reply,
  }) async {
    if (reply.runes.length > 2000) {
      throw const TenantRequestValidationException(
        'Phản hồi tối đa 2.000 ký tự.',
      );
    }
    await _client.rpc(
      'tenant_request_update',
      params: {
        'p_request_id': requestId,
        'p_expected_updated_at': expectedUpdatedAt.toUtc().toIso8601String(),
        'p_edit_reply': true,
        'p_reply': reply.trim(),
      },
    );
  }

  Future<String> signedPhotoUrl(String path) =>
      _client.storage.from(requestPhotosBucket).createSignedUrl(path, 3600);
}

String tenantRequestError(Object error) {
  if (error is TenantRequestValidationException) return userErrorMessage(error);
  if (error is PostgrestException) {
    if (error.code == 'P0001') return userErrorMessage(error);
    if (error.code == 'PGRST202' ||
        error.code == '42883' ||
        error.code == '42703') {
      return 'Chưa cập nhật hệ thống yêu cầu người thuê. Hãy liên hệ chủ nhà trọ/quản trị viên.';
    }
    if (error.code == '42501') {
      return 'Bạn không có quyền thực hiện thao tác này.';
    }
  }
  return 'Không kết nối được. Vui lòng thử lại; nội dung của bạn vẫn được giữ.';
}
