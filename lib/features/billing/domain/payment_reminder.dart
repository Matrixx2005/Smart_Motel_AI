int _asInt(Object? value) => switch (value) {
      int v => v,
      num v => v.toInt(),
      String v => int.tryParse(v) ?? num.tryParse(v)?.toInt() ?? 0,
      _ => 0,
    };

DateTime? _date(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toLocal() : null;

/// Lần nhắc gần nhất của một hóa đơn còn nợ — chủ trọ dùng để biết đã nhắc
/// chưa và người thuê đã mở nhắc nhở hay chưa (`payment_reminder_status`).
class PaymentReminderStatus {
  const PaymentReminderStatus({
    required this.invoiceId,
    required this.count,
    required this.lastSentAt,
    this.seenAt,
  });

  final String invoiceId;
  final int count;
  final DateTime lastSentAt;
  final DateTime? seenAt;

  bool get seen => seenAt != null;

  factory PaymentReminderStatus.fromJson(Map<String, dynamic> json) =>
      PaymentReminderStatus(
        invoiceId: json['invoice_id'] as String,
        count: _asInt(json['count']),
        lastSentAt: _date(json['last_sent_at']) ?? DateTime.now(),
        seenAt: _date(json['seen_at']),
      );
}

/// Nhắc nộp tiền còn hiệu lực mà người thuê nhận được: mỗi hóa đơn còn nợ một
/// mục, kèm số tiền để hiện ngay mà không cần chờ tải danh sách hóa đơn.
class TenantPaymentReminder {
  const TenantPaymentReminder({
    required this.id,
    required this.invoiceId,
    required this.createdAt,
    required this.periodMonth,
    required this.total,
    required this.paidAmount,
    required this.remaining,
    this.dueDate,
    this.message,
    this.seenAt,
  });

  final String id;
  final String invoiceId;
  final String? message;
  final DateTime createdAt;
  final DateTime? seenAt;
  final DateTime periodMonth;
  final DateTime? dueDate;
  final int total;
  final int paidAmount;
  final int remaining;

  bool isOverdue(DateTime now) {
    final due = dueDate;
    if (due == null) return false;
    return DateTime(due.year, due.month, due.day)
        .isBefore(DateTime(now.year, now.month, now.day));
  }

  factory TenantPaymentReminder.fromJson(Map<String, dynamic> json) =>
      TenantPaymentReminder(
        id: json['id'] as String,
        invoiceId: json['invoice_id'] as String,
        message: (json['message'] as String?)?.trim().isEmpty ?? true
            ? null
            : (json['message'] as String).trim(),
        createdAt: _date(json['created_at']) ?? DateTime.now(),
        seenAt: _date(json['seen_at']),
        periodMonth: DateTime.tryParse(json['period_month'] as String? ?? '') ??
            DateTime.now(),
        dueDate: DateTime.tryParse(json['due_date'] as String? ?? ''),
        total: _asInt(json['total']),
        paidAmount: _asInt(json['paid_amount']),
        remaining: _asInt(json['remaining']),
      );
}
