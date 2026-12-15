/// Hình thức thanh toán — khớp enum `payment_method`.
enum PaymentMethod {
  cash('cash', 'Tiền mặt'),
  bankTransfer('bank_transfer', 'Chuyển khoản'),
  other('other', 'Khác');

  const PaymentMethod(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static PaymentMethod fromDb(String value) {
    return PaymentMethod.values.firstWhere(
      (m) => m.dbValue == value,
      orElse: () => PaymentMethod.cash,
    );
  }
}

/// Loại khoản thu/chi — khớp enum `payment_kind`. `invoice` dùng cho
/// thu tiền hóa đơn (xem `features/billing`); `deposit`/`depositRefund`
/// dùng cho luồng thu/hoàn tiền cọc (xem `DepositDialog` trong
/// `features/tenants/presentation/widgets`); `other` chưa có UI riêng.
enum PaymentKind {
  invoice('invoice', 'Thu tiền hóa đơn'),
  deposit('deposit', 'Thu tiền cọc'),
  depositRefund('deposit_refund', 'Hoàn tiền cọc'),
  other('other', 'Khác');

  const PaymentKind(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static PaymentKind fromDb(String value) {
    return PaymentKind.values.firstWhere(
      (k) => k.dbValue == value,
      orElse: () => PaymentKind.other,
    );
  }
}

/// Một khoản thu/chi — khớp bảng `payments`.
class Payment {
  const Payment({
    required this.id,
    this.invoiceId,
    required this.contractId,
    required this.kind,
    required this.amount,
    required this.method,
    required this.paidAt,
    this.reference,
  });

  final String id;
  final String? invoiceId;
  final String contractId;
  final PaymentKind kind;
  final int amount;
  final PaymentMethod method;
  final DateTime paidAt;
  final String? reference;

  factory Payment.fromJson(Map<String, dynamic> json) {
    return Payment(
      id: json['id'] as String,
      invoiceId: json['invoice_id'] as String?,
      contractId: json['contract_id'] as String,
      kind: PaymentKind.fromDb(json['kind'] as String? ?? 'other'),
      amount: _asInt(json['amount']),
      method: PaymentMethod.fromDb(json['method'] as String),
      paidAt: DateTime.parse(json['paid_at'] as String),
      reference: json['reference'] as String?,
    );
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.parse(value);
    return 0;
  }
}
