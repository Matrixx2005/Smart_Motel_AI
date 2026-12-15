import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/providers/supabase_provider.dart';

final chatRepositoryProvider = Provider<ChatRepository>(
    (ref) => ChatRepository(ref.watch(supabaseClientProvider)));

class ChatRepository {
  ChatRepository(this.client);
  final SupabaseClient client;

  Future<List<Map<String, dynamic>>> groups(
      {String? propertyId, String? contractId}) async {
    final rows = await client.rpc('group_chat_list', params: {
      'p_property_id': propertyId,
      'p_contract_id': contractId,
    });
    return (rows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  Future<void> createGroup(String propertyId, String name) async {
    await client.rpc('group_chat_create',
        params: {'p_property_id': propertyId, 'p_name': name});
  }

  Future<void> archiveGroup(String groupId, bool archived) async {
    await client.rpc('group_chat_archive',
        params: {'p_group_id': groupId, 'p_archived': archived});
  }

  Future<void> renameGroup(String groupId, String name) async {
    await client.rpc('group_chat_rename',
        params: {'p_group_id': groupId, 'p_name': name});
  }

  Future<int> groupUnread({String? propertyId, String? contractId}) async =>
      (await client.rpc('group_chat_unread', params: {
        'p_property_id': propertyId,
        'p_contract_id': contractId
      }) as num)
          .toInt();

  Future<Map<String, dynamic>> groupHistory(String groupId,
          {int? before, int? after}) async =>
      Map<String, dynamic>.from(await client.rpc('group_chat_history', params: {
        'p_group_id': groupId,
        'p_before': before,
        'p_after': after,
      }) as Map);

  Future<Map<String, dynamic>> sendGroup(
          String groupId, String clientId, String body) async =>
      Map<String, dynamic>.from(await client.rpc('group_chat_send', params: {
        'p_group_id': groupId,
        'p_client_id': clientId,
        'p_body': body,
      }) as Map);

  Future<void> markGroupRead(String groupId, int lastSeq) =>
      client.rpc('group_chat_mark_read',
          params: {'p_group_id': groupId, 'p_last_seq': lastSeq});

  Future<int> unread({String? contractId, String? propertyId}) async {
    final count = await client.rpc('tenant_chat_unread', params: {
      'p_contract_id': contractId,
      'p_property_id': propertyId,
    });
    return (count as num).toInt();
  }

  Future<List<Map<String, dynamic>>> conversations(String propertyId) async {
    final rows = await client.rpc('tenant_chat_conversations',
        params: {'p_property_id': propertyId});
    return (rows as List).map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<Map<String, dynamic>> history(String contractId,
      {int? before, int? after}) async {
    final result = await client.rpc('tenant_chat_history', params: {
      'p_contract_id': contractId,
      'p_before': before,
      'p_after': after,
    });
    return Map<String, dynamic>.from(result);
  }

  Future<Map<String, dynamic>> send(
      String contractId, String clientId, String body) async {
    final result = await client.rpc('tenant_chat_send', params: {
      'p_contract_id': contractId,
      'p_client_id': clientId,
      'p_body': body,
    });
    return Map<String, dynamic>.from(result);
  }

  Future<void> markRead(String contractId, int lastSeq) =>
      client.rpc('tenant_chat_mark_read',
          params: {'p_contract_id': contractId, 'p_last_seq': lastSeq});
}

String newChatClientId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex =
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
