import '../../../core/utils/currency_formatter.dart';
import '../../tenants/domain/contract.dart';
import 'tenant_portal_data.dart';
import 'tenant_portal_extras.dart';

enum PortalAlertLevel { danger, warning, info }

class PortalAlert {
  const PortalAlert(this.level, this.message);
  final PortalAlertLevel level;
  final String message;
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

String _fmt(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Thông báo tự tính từ dữ liệu cổng: hóa đơn mới, sắp/đã quá hạn, hợp đồng
/// sắp hết hạn. Không cần lịch gửi nền nên luôn đúng tại thời điểm xem.
List<PortalAlert> buildPortalAlerts({
  required DateTime today,
  required List<TenantPortalInvoice> invoices,
  required TenantPortalContract contract,
  PortalRenewal? renewal,
  bool showBilling = true,
}) {
  final now = _day(today);
  final alerts = <PortalAlert>[];

  if (showBilling) {
    for (final inv in invoices) {
      const unpaid = {'issued', 'partially_paid', 'overdue'};
      if (!unpaid.contains(inv.status.dbValue) || inv.remaining <= 0) continue;
      final label = 'tháng ${inv.periodMonth.month}/${inv.periodMonth.year}';
      final due = inv.dueDate == null ? null : _day(inv.dueDate!);
      if (due != null && due.isBefore(now)) {
        final late = now.difference(due).inDays;
        alerts.add(PortalAlert(PortalAlertLevel.danger,
            'Hóa đơn $label đã quá hạn $late ngày, còn lại ${formatCurrency(inv.remaining)}.'));
      } else if (due != null && now.difference(due).inDays >= -3) {
        final left = due.difference(now).inDays;
        alerts.add(PortalAlert(PortalAlertLevel.warning,
            'Hóa đơn $label ${left == 0 ? 'đến hạn hôm nay' : 'sắp đến hạn sau $left ngày'} (${_fmt(due)}), còn lại ${formatCurrency(inv.remaining)}.'));
      } else if (inv.issueDate != null &&
          now.difference(_day(inv.issueDate!)).inDays <= 7) {
        alerts.add(PortalAlert(PortalAlertLevel.info,
            'Có hóa đơn mới $label: ${formatCurrency(inv.total)}${due == null ? '' : ', hạn thanh toán ${_fmt(due)}'}.'));
      }
    }
  }

  if (contract.status == ContractStatus.active && contract.endDate != null) {
    final end = _day(contract.endDate!);
    final left = end.difference(now).inDays;
    final requested = renewal?.isPending == true;
    if (left < 0) {
      alerts.add(PortalAlert(PortalAlertLevel.danger,
          'Hợp đồng đã quá hạn ${-left} ngày (${_fmt(end)}). ${requested ? 'Yêu cầu gia hạn của bạn đang chờ chủ trọ.' : 'Hãy liên hệ chủ trọ hoặc gửi yêu cầu gia hạn.'}'));
    } else if (left <= 30) {
      alerts.add(PortalAlert(
          left <= 7 ? PortalAlertLevel.danger : PortalAlertLevel.warning,
          'Hợp đồng sẽ hết hạn sau $left ngày (${_fmt(end)}). ${requested ? 'Yêu cầu gia hạn của bạn đang chờ chủ trọ.' : 'Bạn có thể gửi yêu cầu gia hạn trong mục Cá nhân.'}'));
    }
  }
  return alerts;
}
