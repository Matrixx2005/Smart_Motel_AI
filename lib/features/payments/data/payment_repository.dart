import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/payment.dart';
import '../../../core/utils/operation_identity.dart';

/// Lỗi nghiệp vụ khi ghi nhận thu/hoàn tiền cọc — hiển thị trực tiếp
/// cho người dùng (khác với lỗi Postgrest thô).
class PaymentValidationException implements Exception {
  const PaymentValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thao tác dữ liệu cho bảng `payments`.
///
/// KHÔNG tự cập nhật `invoices.paid_amount`/`status` hay
/// `contracts.deposit_status` ở đây — các trigger
/// `recalc_invoice_after_payment` (migration gốc) và
/// `recalc_deposit_status_after_payment`
/// (`database/deposit_refund_sync.sql`) tự làm việc đó mỗi khi thêm/
/// sửa/xóa một dòng `payments`. Repository chỉ cần ghi payment, phần
/// còn lại Postgres tự lo.
class PaymentRepository {
  PaymentRepository(this._client);

  final SupabaseClient _client;

  Future<List<Payment>> fetchPaymentsForInvoice(String invoiceId) async {
    final rows = await _client
        .from('payments')
        .select()
        .eq('invoice_id', invoiceId)
        .eq('kind', 'invoice')
        .order('paid_at', ascending: false);

    return (rows as List)
        .map((row) => Payment.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  /// Ghi nhận một khoản thu cho hóa đơn [invoiceId] (của hợp đồng
  /// [contractId] — `payments.contract_id` là bắt buộc trong schema dù
  /// đã có `invoice_id`, nên cần truyền cả hai).
  Future<void> recordInvoicePayment({
    required String invoiceId,
    required String contractId,
    required int amount,
    required PaymentMethod method,
    required DateTime paidAt,
    String? reference,
    String? requestId,
  }) async {
    if (amount <= 0) {
      throw const PaymentValidationException('Số tiền phải lớn hơn 0.');
    }
    await _client.rpc('record_payment_once', params: {
      'p_request_id': requestId ?? newOperationId(),
      'p_contract_id': contractId,
      'p_invoice_id': invoiceId,
      'p_kind': 'invoice',
      'p_amount': amount,
      'p_method': method.dbValue,
      'p_paid_at': paidAt.toUtc().toIso8601String(),
      'p_reference': reference,
    });
  }

  Future<void> deletePayment(String paymentId) async {
    await _client.from('payments').delete().eq('id', paymentId);
  }

  // -------------------------------------------------------------
  // Tiền cọc (payments.kind = 'deposit' / 'deposit_refund')
  // -------------------------------------------------------------

  /// Lịch sử thu + hoàn cọc của MỘT hợp đồng, mới nhất trước — dùng
  /// cho `DepositDialog`.
  Future<List<Payment>> fetchDepositPayments(String contractId) async {
    final rows = await _client
        .from('payments')
        .select()
        .eq('contract_id', contractId)
        .inFilter('kind', ['deposit', 'deposit_refund']).order('paid_at',
            ascending: false);

    return (rows as List)
        .map((row) => Payment.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  /// Ghi nhận một khoản ĐÃ THU tiền cọc — chỉ là biên nhận lưu lại
  /// (số tiền cọc phải hoàn vẫn luôn là `contracts.deposit_amount`,
  /// không cộng dồn từ các khoản thu này), nên không validate theo
  /// tổng đã thu trước đó.
  Future<void> recordDepositCollected({
    required String contractId,
    required int amount,
    required PaymentMethod method,
    required DateTime paidAt,
    String? reference,
    String? requestId,
  }) async {
    if (amount <= 0) {
      throw const PaymentValidationException('Số tiền phải lớn hơn 0.');
    }
    await _client.rpc('record_payment_once', params: {
      'p_request_id': requestId ?? newOperationId(),
      'p_contract_id': contractId,
      'p_invoice_id': null,
      'p_kind': 'deposit',
      'p_amount': amount,
      'p_method': method.dbValue,
      'p_paid_at': paidAt.toUtc().toIso8601String(),
      'p_reference': reference,
    });
  }

  /// Database khóa hợp đồng, kiểm tra số cọc còn giữ và chống ghi trùng khi thử lại.
  Future<void> recordDepositRefund({
    required String contractId,
    required int amount,
    required PaymentMethod method,
    required DateTime paidAt,
    String? reference,
    String? requestId,
  }) async {
    if (amount <= 0) {
      throw const PaymentValidationException('Số tiền phải lớn hơn 0.');
    }
    await _client.rpc('record_payment_once', params: {
      'p_request_id': requestId ?? newOperationId(),
      'p_contract_id': contractId,
      'p_invoice_id': null,
      'p_kind': 'deposit_refund',
      'p_amount': amount,
      'p_method': method.dbValue,
      'p_paid_at': paidAt.toUtc().toIso8601String(),
      'p_reference': reference,
    });
  }
}
