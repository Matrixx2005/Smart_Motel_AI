import 'tenant_portal_data.dart';

enum TenantInvoiceTiming {
  overdue,
  dueToday,
  undated,
  upcoming,
  paid,
  unpublished
}

DateTime invoiceDay(DateTime value) =>
    DateTime(value.year, value.month, value.day);

extension TenantInvoicePayment on TenantPortalInvoice {
  bool get isPublished => !{'draft', 'void'}.contains(status.dbValue);
  bool get canPay => isPublished && remaining > 0;

  TenantInvoiceTiming timing(DateTime now) {
    if (!isPublished) return TenantInvoiceTiming.unpublished;
    if (remaining <= 0) return TenantInvoiceTiming.paid;
    final due = dueDate;
    if (due == null) {
      return status.dbValue == 'overdue'
          ? TenantInvoiceTiming.overdue
          : TenantInvoiceTiming.undated;
    }
    final comparison = invoiceDay(due).compareTo(invoiceDay(now));
    if (comparison < 0) return TenantInvoiceTiming.overdue;
    if (comparison == 0) return TenantInvoiceTiming.dueToday;
    return TenantInvoiceTiming.upcoming;
  }

  String paymentTimingLabel(DateTime now) => switch (timing(now)) {
        TenantInvoiceTiming.overdue => 'Quá hạn',
        TenantInvoiceTiming.dueToday => 'Đến hạn hôm nay',
        TenantInvoiceTiming.upcoming => 'Chưa đến hạn · Có thể thanh toán sớm',
        TenantInvoiceTiming.undated => 'Chưa có hạn thanh toán',
        TenantInvoiceTiming.paid => 'Đã thanh toán',
        TenantInvoiceTiming.unpublished => status.label,
      };
}

/// Unpaid invoices are ordered by urgency, then earliest due date.
/// Paid invoices stay at the end, newest period first.
int compareTenantInvoices(
    TenantPortalInvoice a, TenantPortalInvoice b, DateTime now) {
  final priority = a.timing(now).index.compareTo(b.timing(now).index);
  if (priority != 0) return priority;
  if (!a.canPay) return b.periodMonth.compareTo(a.periodMonth);
  final due =
      (a.dueDate ?? a.periodMonth).compareTo(b.dueDate ?? b.periodMonth);
  return due != 0 ? due : a.id.compareTo(b.id);
}
