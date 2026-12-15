import 'package:supabase_flutter/supabase_flutter.dart';
import '../../rooms/data/picked_image.dart';
import '../domain/tenant_request.dart';
import '../domain/request_evidence.dart';
import 'tenant_requests_repository.dart' show requestPhotosBucket;

class PortalRequestHistory {
  const PortalRequestHistory(this.page, {required this.canSubmit});
  final TenantRequestPage page;
  final bool canSubmit;
}

class TenantRequestPortalRepository {
  TenantRequestPortalRepository(this._client);
  final SupabaseClient _client;

  Future<PortalRequestHistory> history(
    PortalRequestIdentity identity, {
    int page = 0,
  }) async {
    final result = await _client.rpc(
      'tenant_portal_request_history',
      params: {...identity.rpcParams, 'p_offset': page * 10, 'p_limit': 10},
    );
    final json = Map<String, dynamic>.from(result as Map);
    return PortalRequestHistory(
      TenantRequestPage.fromJson(json),
      canSubmit: json['can_submit'] == true,
    );
  }

  Future<void> submitFeedback({
    required String requestId,
    required int rating,
    String? comment,
  }) async {
    await _client.rpc(
      'tenant_request_submit_feedback',
      params: {
        'p_request_id': requestId,
        'p_rating': rating,
        'p_comment': comment?.trim(),
      },
    );
  }

  Future<String> submit({
    required PortalRequestIdentity identity,
    required String clientRequestId,
    required TenantRequestCategory category,
    required String description,
    required List<PickedImage> photos,
    void Function(int done, int total)? onProgress,
  }) async {
    final validation = validateRequestDescription(description);
    if (validation != null) throw TenantRequestValidationException(validation);
    validateEvidence(photos);
    final prepared = Map<String, dynamic>.from(
      await _client.rpc(
        'tenant_portal_begin_request',
        params: {
          ...identity.rpcParams,
          'p_client_request_id': clientRequestId,
          'p_extensions': photos.map(evidenceExtension).toList(),
        },
      ) as Map,
    );
    if (prepared['already_submitted'] == true) {
      return 'Yêu cầu đã được gửi thành công.';
    }
    final paths = (prepared['photo_paths'] as List).cast<String>();
    final uploaded =
        (prepared['uploaded_paths'] as List? ?? []).cast<String>().toSet();
    if (paths.length != photos.length) {
      throw const TenantRequestValidationException(
        'Phiên tải ảnh không hợp lệ. Vui lòng tạo lượt gửi mới.',
      );
    }
    for (var i = 0; i < photos.length; i++) {
      onProgress?.call(i, photos.length);
      if (!uploaded.contains(paths[i])) {
        await _client.storage.from(requestPhotosBucket).uploadBinary(
              paths[i],
              photos[i].bytes,
              fileOptions: FileOptions(
                contentType: photos[i].mimeType,
                upsert: false,
              ),
            );
      }
      onProgress?.call(i + 1, photos.length);
    }
    final result = Map<String, dynamic>.from(
      await _client.rpc(
        'tenant_portal_submit_request_v2',
        params: {
          ...identity.rpcParams,
          'p_client_request_id': clientRequestId,
          'p_batch_id': prepared['batch_id'],
          'p_category': category.dbValue,
          'p_description': description.trim(),
        },
      ) as Map,
    );
    if (result['ok'] != true) {
      throw TenantRequestValidationException(
        result['message'] as String? ?? 'Không thể gửi yêu cầu.',
      );
    }
    return result['message'] as String? ?? 'Đã gửi yêu cầu thành công.';
  }

  Future<Map<String, String>> photoUrls(
    PortalRequestIdentity identity,
    List<String> paths,
  ) async {
    final response = await _client.functions.invoke(
      'tenant-request-evidence',
      body: {
        'contract_id': identity.contractId,
        'room_code': identity.roomCode,
        'phone': identity.phone,
        'paths': paths,
      },
    );
    final json = Map<String, dynamic>.from(response.data as Map);
    return Map<String, String>.from(json['urls'] as Map? ?? {});
  }
}
