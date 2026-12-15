import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../auth/application/auth_providers.dart';

typedef NotificationScope = ({String? propertyId, String? contractId});

class AppNotice {
  AppNotice(Map<String, dynamic> row)
      : id = row['id'] as String,
        title = row['title'] as String,
        body = row['body'] as String,
        kind = row['kind'] as String,
        targetId = row['target_id'] as String,
        contractId = row['contract_id'] as String,
        isRead = row['is_read'] == true,
        createdAt = DateTime.parse(row['created_at'] as String).toLocal(),
        payload = Map<String, dynamic>.from(row['payload'] as Map? ?? {});
  final String id, title, body, kind, targetId, contractId;
  final bool isRead;
  final DateTime createdAt;
  final Map<String, dynamic> payload;
}

class NotificationFeed {
  const NotificationFeed(this.items, this.unreadCount);
  final List<AppNotice> items;
  final int unreadCount;
  factory NotificationFeed.fromJson(Map<String, dynamic> json) =>
      NotificationFeed(
        (json['items'] as List? ?? [])
            .map((row) => AppNotice(Map<String, dynamic>.from(row as Map)))
            .toList(),
        (json['unread_count'] as num? ?? 0).toInt(),
      );
}

class InAppNotificationRepository {
  InAppNotificationRepository(this.client);
  final SupabaseClient client;
  Map<String, dynamic> _params(NotificationScope scope) => {
        'p_property_id': scope.propertyId,
        'p_contract_id': scope.contractId,
      };
  Future<NotificationFeed> load(NotificationScope scope) async =>
      NotificationFeed.fromJson(Map<String, dynamic>.from(await client
          .rpc('app_notifications', params: _params(scope)) as Map));
  Future<void> markRead(NotificationScope scope, {String? id}) async {
    await client.rpc('app_notifications_mark_read',
        params: {..._params(scope), 'p_id': id});
  }
}

final inAppNotificationRepositoryProvider =
    Provider<InAppNotificationRepository>((ref) =>
        InAppNotificationRepository(ref.watch(supabaseClientProvider)));

final inAppNotificationsProvider = FutureProvider.autoDispose
    .family<NotificationFeed, NotificationScope>((ref, scope) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return const NotificationFeed([], 0);
  Timer? timer;
  void start() {
    timer?.cancel();
    timer = Timer(const Duration(seconds: 15), ref.invalidateSelf);
  }

  start();
  ref.onDispose(() => timer?.cancel());
  ref.onCancel(() => timer?.cancel());
  ref.onResume(() {
    start();
    ref.invalidateSelf();
  });
  return ref.watch(inAppNotificationRepositoryProvider).load(scope);
});
