import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../domain/tenant_portal_data.dart';
import 'tenant_portal_contract_summary.dart' show fmtDate;

/// Mục "Lịch sử thanh toán" — các khoản ĐÃ thu thực tế (bảng
/// `payments`, tối đa 12 lần gần nhất), KHÁC với trạng thái hóa đơn ở
/// `TenantPortalInvoicesSection` (đó là khoản PHẢI trả). Ẩn hoàn toàn
/// khi [showBilling] = false (danh sách luôn rỗng trong trường hợp đó,
/// ẩn ở tầng SQL) — không hiện mục này để tránh gây hiểu lầm là nhà
/// trọ chưa thu tiền lần nào.
class TenantPortalPaymentHistorySection extends StatelessWidget {
  const TenantPortalPaymentHistorySection({
    super.key,
    required this.payments,
    required this.showBilling,
  });

  final List<TenantPortalPayment> payments;
  final bool showBilling;

  @override
  Widget build(BuildContext context) {
    if (!showBilling) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Lịch sử thanh toán',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (payments.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text('Chưa có khoản thanh toán nào.',
                style: TextStyle(color: context.colors.textSecondary)),
          )
        else
          Card(
            child: Column(
              children: [
                for (final payment in payments)
                  ListTile(
                    dense: true,
                    leading: Icon(
                      payment.kind.dbValue == 'deposit_refund'
                          ? AppIcons.undo
                          : AppIcons.payments,
                    ),
                    title: Text(
                        '${payment.kind.label} • ${formatCurrency(payment.amount)}'),
                    subtitle: Text(
                        '${payment.method.label} • ${fmtDate(payment.paidAt)}'),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
