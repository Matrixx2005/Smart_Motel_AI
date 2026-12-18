import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/payment_reminder.dart';

/// Nhắc nộp tiền trong ứng dụng (`database/payment_reminders.sql`). Mọi kiểm
/// tra quyền, trạng thái hóa đơn và giới hạn tần suất nằm ở các RPC.
class PaymentReminderRepository {
  PaymentReminderRepository(this._client);

  final SupabaseClient _client;

  Future<void> send({required String invoiceId, String? message}) async {
    final text = message?.trim() ?? '';
    await _client.rpc('send_payment_reminder', params: {
      'p_invoice_id': invoiceId,
      'p_message': text.isEmpty ? null : text,
    });
  }

  Future<Map<String, PaymentReminderStatus>> statusForProperty(
      String propertyId) async {
    final rows = await _client.rpc('payment_reminder_status',
            params: {'p_property_id': propertyId}) as List? ??
        const [];
    return {
      for (final row in rows)
        if (row is Map)
          (row['invoice_id'] as String):
              PaymentReminderStatus.fromJson(Map<String, dynamic>.from(row)),
    };
  }

  Future<List<TenantPaymentReminder>> forTenant(String contractId) async {
    final rows = await _client.rpc('tenant_payment_reminders',
            params: {'p_contract_id': contractId}) as List? ??
        const [];
    return [
      for (final row in rows)
        if (row is Map)
          TenantPaymentReminder.fromJson(Map<String, dynamic>.from(row)),
    ];
  }

  Future<void> markSeen(String contractId, List<String> ids) async {
    if (ids.isEmpty) return;
    await _client.rpc('tenant_payment_reminders_seen',
        params: {'p_contract_id': contractId, 'p_ids': ids});
  }
}
