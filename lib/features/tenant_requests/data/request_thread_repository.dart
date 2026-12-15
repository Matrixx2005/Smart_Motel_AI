import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/providers/supabase_provider.dart';
import '../../chat/data/chat_repository.dart' show newChatClientId;

class RequestMessage {
  const RequestMessage({
    required this.id,
    required this.authorKind,
    required this.authorName,
    required this.body,
    required this.createdAt,
  });
  final String id;
  final String authorKind; // tenant | landlord
  final String authorName;
  final String body;
  final DateTime createdAt;
  bool get fromLandlord => authorKind == 'landlord';

  factory RequestMessage.fromJson(Map<String, dynamic> json) => RequestMessage(
        id: json['id'] as String,
        authorKind: json['author_kind'] as String,
        authorName: json['author_name'] as String? ?? '',
        body: json['body'] as String? ?? '',
        createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
      );
}

/// Trao đổi qua lại trong từng yêu cầu (dùng chung cho người thuê và chủ trọ;
/// quyền được kiểm tra ở database).
class RequestThreadRepository {
  RequestThreadRepository(this._client);
  final SupabaseClient _client;

  Future<List<RequestMessage>> thread(String requestId) async {
    final rows = await _client
        .rpc('tenant_request_thread', params: {'p_request_id': requestId});
    return (rows as List)
        .map(
            (r) => RequestMessage.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  Future<void> post(String requestId, String body, {String? clientId}) async {
    await _client.rpc('tenant_request_post_message_once', params: {
      'p_request_id': requestId,
      'p_body': body,
      'p_client_id': clientId ?? newChatClientId()
    });
  }
}

final requestThreadRepositoryProvider = Provider<RequestThreadRepository>(
    (ref) => RequestThreadRepository(ref.watch(supabaseClientProvider)));
