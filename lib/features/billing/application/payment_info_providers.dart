import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/providers/supabase_provider.dart';
import '../domain/payment_info.dart';

class PaymentInfoRepository {
  PaymentInfoRepository(this._client);
  final SupabaseClient _client;

  Future<PaymentInfo> fetch(String propertyId) async {
    final result = await _client
        .rpc('management_payment_info', params: {'p_property_id': propertyId});
    return PaymentInfo.fromJson(
        result is Map ? Map<String, dynamic>.from(result) : null);
  }

  /// [qrImage] = null giữ ảnh cũ; [clearQr] = true xóa ảnh.
  Future<void> save({
    required String propertyId,
    String? bankName,
    String? accountNumber,
    String? accountHolder,
    String? transferNote,
    String? qrImage,
    bool clearQr = false,
  }) async {
    await _client.rpc('management_save_payment_info', params: {
      'p_property_id': propertyId,
      'p_bank': bankName,
      'p_number': accountNumber,
      'p_holder': accountHolder,
      'p_note': transferNote,
      'p_qr': qrImage,
      'p_clear_qr': clearQr,
    });
  }
}

final paymentInfoRepositoryProvider = Provider<PaymentInfoRepository>(
    (ref) => PaymentInfoRepository(ref.watch(supabaseClientProvider)));

/// Thông tin thanh toán của một nhà trọ (phía chủ trọ).
final paymentInfoProvider =
    FutureProvider.autoDispose.family<PaymentInfo, String>((ref, propertyId) {
  return ref.watch(paymentInfoRepositoryProvider).fetch(propertyId);
});
