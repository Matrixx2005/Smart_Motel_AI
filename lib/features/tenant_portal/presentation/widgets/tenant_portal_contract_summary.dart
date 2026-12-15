import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../shared/widgets/status_chip.dart';
import '../../../tenants/domain/contract.dart';
import '../../domain/tenant_portal_data.dart';

String fmtDate(DateTime? d) {
  if (d == null) return '—';
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

/// Thẻ thông tin hợp đồng ở đầu kết quả tra cứu — LUÔN hiện phòng,
/// người thuê, thời hạn, trạng thái (thông tin cơ bản để biết hợp
/// đồng có hiệu lực không, không phải thông tin tài chính nhạy cảm).
/// Tiền thuê/tiền cọc CHỈ hiện khi [settings.showBilling] — khi tắt,
/// [TenantPortalContract.monthlyRent]/`depositAmount`/`depositStatus`
/// đã là `null` ngay từ RPC (ẩn ở tầng SQL), nên ở đây chỉ cần kiểm
/// tra null để quyết định vẽ hay không, không cần đọc lại [settings].
class TenantPortalContractSummary extends StatelessWidget {
  const TenantPortalContractSummary({
    super.key,
    required this.contract,
    required this.tenants,
  });

  final TenantPortalContract contract;
  final List<TenantPortalTenant> tenants;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Phòng ${contract.roomCode}',
                      style: Theme.of(context).textTheme.titleLarge),
                ),
                StatusChip(
                  label: contract.status.label,
                  color: contract.status == ContractStatus.active
                      ? AppSemanticColor.success
                      : AppSemanticColor.neutral,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('Người thuê: ${tenants.map((t) => t.fullName).join(', ')}'),
            const SizedBox(height: 4),
            Text(
                'Thời hạn: ${fmtDate(contract.startDate)} — ${fmtDate(contract.endDate)}'),
            if (contract.monthlyRent != null) ...[
              const SizedBox(height: 4),
              Text(
                  'Tiền thuê: ${formatCurrency(contract.monthlyRent!)} / tháng'),
            ],
            if (contract.depositAmount != null &&
                contract.depositStatus != null) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  Text('Tiền cọc: ${formatCurrency(contract.depositAmount!)}'),
                  const SizedBox(width: 8),
                  StatusChip(
                    label: contract.depositStatus!.label,
                    color: contract.depositStatus == DepositStatus.refunded
                        ? AppSemanticColor.success
                        : contract.depositStatus ==
                                DepositStatus.partiallyRefunded
                            ? AppSemanticColor.warning
                            : AppSemanticColor.neutral,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
