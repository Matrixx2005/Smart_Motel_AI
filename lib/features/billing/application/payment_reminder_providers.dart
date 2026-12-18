import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../../properties/application/property_providers.dart';
import '../data/payment_reminder_repository.dart';
import '../domain/payment_reminder.dart';

final paymentReminderRepositoryProvider =
    Provider<PaymentReminderRepository>((ref) {
  return PaymentReminderRepository(ref.watch(supabaseClientProvider));
});

/// Lần nhắc gần nhất theo hóa đơn còn nợ của nhà trọ đang chọn.
final paymentReminderStatusProvider =
    FutureProvider.autoDispose<Map<String, PaymentReminderStatus>>((ref) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return const {};
  return ref
      .watch(paymentReminderRepositoryProvider)
      .statusForProperty(property.id);
});

/// Nhắc nộp tiền còn hiệu lực của người thuê theo hợp đồng. Tự tải lại mỗi
/// phút để nhắc mới hiện ra cả khi người thuê đang mở ứng dụng.
final tenantPaymentRemindersProvider = FutureProvider.autoDispose
    .family<List<TenantPaymentReminder>, String>((ref, contractId) {
  final timer = Timer(const Duration(minutes: 1), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return ref.watch(paymentReminderRepositoryProvider).forTenant(contractId);
});
