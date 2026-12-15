import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../data/debt_notification_repository.dart';
import '../data/push_subscription_repository.dart';

final debtNotificationRepositoryProvider =
    Provider<DebtNotificationRepository>((ref) {
  return DebtNotificationRepository(ref.watch(supabaseClientProvider));
});

final pushSubscriptionRepositoryProvider =
    Provider<PushSubscriptionRepository>((ref) {
  return PushSubscriptionRepository(ref.watch(supabaseClientProvider));
});
