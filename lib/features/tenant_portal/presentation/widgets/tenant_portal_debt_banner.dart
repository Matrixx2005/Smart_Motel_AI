import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../domain/tenant_invoice_timing.dart';
import '../../domain/tenant_portal_data.dart';

/// Banner "còn nợ" ở ĐẦU kết quả tra cứu — tính trực tiếp từ
/// [TenantPortalResult.invoices] đã có sẵn (không cần RPC mới), tổng
/// hợp y hệt số liệu đã hiện ở `TenantPortalInvoicesSection` nhưng rút
/// gọn ở một dòng để người thuê thấy ngay không cần kéo xuống.
///
/// Chỉ hiện khi [showBilling] = true — khi tắt, [invoices] luôn rỗng
/// (ẩn ở tầng SQL, xem mục 32.1) nên không có gì để tính.
class TenantPortalDebtBanner extends StatelessWidget {
  const TenantPortalDebtBanner({
    super.key,
    required this.invoices,
    required this.showBilling,
  });

  final List<TenantPortalInvoice> invoices;
  final bool showBilling;

  @override
  Widget build(BuildContext context) {
    if (!showBilling) return const SizedBox.shrink();

    final now = DateTime.now();
    final unpaid = invoices.where((inv) => inv.canPay).toList();
    if (unpaid.isEmpty) {
      return Card(
        color: AppSemanticColor.success.resolve(context).background,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(AppIcons.checkCircle,
                  color: AppSemanticColor.success.resolve(context).foreground),
              const SizedBox(width: 8),
              const Expanded(
                  child:
                      Text('Không còn khoản nợ nào — đã thanh toán đầy đủ.')),
            ],
          ),
        ),
      );
    }

    final overdue = unpaid
        .where((inv) => inv.timing(now) == TenantInvoiceTiming.overdue)
        .length;
    final due = unpaid
        .where((inv) => {
              TenantInvoiceTiming.overdue,
              TenantInvoiceTiming.dueToday
            }.contains(inv.timing(now)))
        .toList();
    final upcoming = unpaid
        .where((inv) => inv.timing(now) == TenantInvoiceTiming.upcoming)
        .toList();
    final undated = unpaid
        .where((inv) => inv.timing(now) == TenantInvoiceTiming.undated)
        .length;
    final dueTotal = due.fold<int>(0, (sum, inv) => sum + inv.remaining);
    final earlyTotal = upcoming.fold<int>(0, (sum, inv) => sum + inv.remaining);
    final color = overdue > 0
        ? AppSemanticColor.danger
        : due.isNotEmpty
            ? AppSemanticColor.warning
            : AppSemanticColor.info;

    return Card(
      color: color.resolve(context).background,
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(AppIcons.notificationsActive,
                color: color.resolve(context).foreground),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${due.isEmpty ? 'Chưa có hóa đơn đến hạn.' : 'Đến hạn & quá hạn: ${formatCurrency(dueTotal)}${overdue > 0 ? ' ($overdue hóa đơn quá hạn)' : ''}.'}'
                '${upcoming.isEmpty ? '' : ' Có thể thanh toán sớm: ${formatCurrency(earlyTotal)}.'}'
                '${undated == 0 ? '' : ' $undated hóa đơn chưa có hạn thanh toán.'}'
                ' Xem chi tiết ở mục Hóa đơn.',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
