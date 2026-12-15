import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../domain/tenant_portal_data.dart';

/// Mục "Dịch vụ đang dùng" — tên/cách tính/số lượng LUÔN hiện (giống
/// tiện nghi phòng, không phải số liệu tài chính nhạy cảm); đơn
/// giá/thành tiền chỉ hiện khi [showBilling] (đã `null` từ RPC khi
/// tắt, xem [TenantPortalService.unitPrice]/`amount`).
class TenantPortalServicesSection extends StatelessWidget {
  const TenantPortalServicesSection({
    super.key,
    required this.services,
    required this.showBilling,
  });

  final List<TenantPortalService> services;
  final bool showBilling;

  @override
  Widget build(BuildContext context) {
    final active = services.where((s) => s.isActive).toList();
    if (active.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Dịch vụ đang dùng',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              for (final service in active)
                ListTile(
                  dense: true,
                  leading: const Icon(AppIcons.roomService),
                  title: Text(service.name),
                  subtitle: Text(
                    '${service.billingType.label} • số lượng: '
                    '${service.quantity == service.quantity.roundToDouble() ? service.quantity.toInt() : service.quantity}'
                    ' ${service.billingType.unitLabel}',
                  ),
                  trailing: showBilling && service.amount != null
                      ? Text(formatCurrency(service.amount!))
                      : null,
                ),
              if (showBilling)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'Số tiền trên là đơn giá × số lượng cho một kỳ, không phải '
                      'khoản phải trả tháng này — xem chi tiết ở mục Hóa đơn.',
                      style: TextStyle(
                          color: context.colors.textSecondary, fontSize: 12),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
