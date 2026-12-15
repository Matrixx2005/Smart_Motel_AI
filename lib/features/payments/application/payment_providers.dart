import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../data/payment_repository.dart';
import '../domain/payment.dart';

final paymentRepositoryProvider = Provider<PaymentRepository>((ref) {
  return PaymentRepository(ref.watch(supabaseClientProvider));
});

/// Lịch sử thanh toán của một hóa đơn. Sau khi ghi/xóa thanh toán, gọi
/// `ref.invalidate(paymentsForInvoiceProvider(invoiceId))`.
final paymentsForInvoiceProvider =
    FutureProvider.family<List<Payment>, String>((ref, invoiceId) async {
  return ref.read(paymentRepositoryProvider).fetchPaymentsForInvoice(invoiceId);
});

/// Lịch sử thu + hoàn tiền cọc của một hợp đồng. Sau khi ghi nhận
/// thu/hoàn cọc, gọi `ref.invalidate(depositPaymentsProvider(contractId))`
/// VÀ `ref.invalidate(contractsProvider)` (vì `deposit_status` trên
/// `ContractView` có thể đã đổi theo trigger).
final depositPaymentsProvider =
    FutureProvider.family<List<Payment>, String>((ref, contractId) async {
  return ref.read(paymentRepositoryProvider).fetchDepositPayments(contractId);
});
