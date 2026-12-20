import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/user_error.dart';
import '../../../properties/application/property_providers.dart';
import '../../../members/application/member_providers.dart';
import '../../application/billing_providers.dart';
import '../../domain/meter_correction.dart';
import '../../domain/meter_sheet.dart';
import '../../domain/meter_type.dart';

/// Cảnh báo hóa đơn đã lập có chỉ số đồng hồ nhưng chưa tính tiền điện/nước
/// (thường do lập hóa đơn trước khi ghi chỉ số), kèm nút bổ sung.
class MissingMeterLinesNotice extends ConsumerWidget {
  const MissingMeterLinesNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(canManageProvider)) return const SizedBox.shrink();
    final invoices = ref.watch(missingMeterLinesProvider).valueOrNull;
    if (invoices == null || invoices.isEmpty) return const SizedBox.shrink();
    final missing =
        invoices.fold<int>(0, (s, i) => s + i.newTotal - i.oldTotal);
    return Card(
      key: const ValueKey('missing-meter-lines'),
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      color: context.colors.warningBg,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Icon(AppIcons.warningAmber, color: context.colors.warning),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    '${invoices.length} hóa đơn có chỉ số nhưng chưa tính tiền điện/nước',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(
                    missing > 0
                        ? 'Đang thu thiếu khoảng ${formatCurrency(missing)}.'
                        : 'Cần bổ sung để thu đúng.',
                    style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonal(
            key: const ValueKey('missing-meter-lines-open'),
            onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => MissingMeterLinesDialog(invoices: invoices)),
            child: const Text('Xem'),
          ),
        ]),
      ),
    );
  }
}

class MissingMeterLinesDialog extends ConsumerStatefulWidget {
  const MissingMeterLinesDialog({super.key, required this.invoices});
  final List<MissingMeterInvoice> invoices;

  @override
  ConsumerState<MissingMeterLinesDialog> createState() =>
      _MissingMeterLinesDialogState();
}

class _MissingMeterLinesDialogState
    extends ConsumerState<MissingMeterLinesDialog> {
  bool _saving = false;
  String? _error;

  Future<void> _apply() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final property = ref.read(currentPropertyProvider)?.id;
    try {
      final done = await ref
          .read(billingRepositoryProvider)
          .fillMissingMeterLines(propertyId: property!, apply: true);
      final count = done.where((i) => i.lines.isNotEmpty).length;
      ref.invalidate(missingMeterLinesProvider);
      ref.invalidate(invoicesForPeriodProvider);
      ref.invalidate(outstandingInvoicesProvider);
      ref.invalidate(dashboardStatsProvider);
      if (mounted) Navigator.pop(context);
      messenger.showSnackBar(SnackBar(
          content: Text('Đã bổ sung tiền điện/nước cho $count hóa đơn.')));
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = userErrorMessage(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = ref.watch(isOwnerProvider);
    final ready = widget.invoices.where((i) => i.lines.isNotEmpty).length;
    final muted = TextStyle(color: context.colors.textSecondary, fontSize: 12);
    return AlertDialog(
      title: const Text('Hóa đơn thiếu tiền điện/nước'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                  'Các hóa đơn dưới đây được lập khi chưa có chỉ số, nên chưa '
                  'có dòng tiền điện/nước. Bổ sung sẽ tính theo chỉ số đã ghi '
                  'và đơn giá của tháng đó; khoản đã thu giữ nguyên.',
                  style: TextStyle(fontSize: 13)),
              const SizedBox(height: 12),
              for (final inv in widget.invoices)
                Container(
                  key: ValueKey('missing-${inv.invoiceId}'),
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    border: Border.all(color: context.colors.border),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(
                          child: Text(
                              'Phòng ${inv.roomCode} · Hóa đơn '
                              'T${inv.periodMonth.month}/${inv.periodMonth.year}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                        if (inv.lines.isNotEmpty)
                          Text(
                              '+${formatCurrency(inv.newTotal - inv.oldTotal)}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                      ]),
                      const SizedBox(height: 4),
                      for (final l in inv.lines)
                        Text(
                            '${l.type == MeterType.electricity ? 'Điện' : 'Nước'}: '
                            '${formatMeter(l.start)} → ${formatMeter(l.end)} = '
                            '${formatMeter(l.quantity)} ${l.type.unit} × '
                            '${formatCurrency(l.unitPrice)}',
                            style: muted),
                      if (inv.lines.isNotEmpty)
                        Text(
                            'Tổng ${formatCurrency(inv.oldTotal)} → '
                            '${formatCurrency(inv.newTotal)}',
                            style: muted),
                      if (inv.problem != null)
                        Text('Chưa tính được: ${inv.problem}.',
                            style: TextStyle(
                                color: context.colors.danger, fontSize: 12)),
                    ],
                  ),
                ),
              if (!isOwner)
                Text('Chỉ chủ trọ được bổ sung vào hóa đơn đã lập.',
                    style: muted),
              if (_error != null)
                Text(_error!, style: TextStyle(color: context.colors.danger)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('Để sau')),
        if (isOwner)
          FilledButton(
            key: const ValueKey('missing-meter-lines-apply'),
            onPressed: _saving || ready == 0 ? null : _apply,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : Text('Bổ sung $ready hóa đơn'),
          ),
      ],
    );
  }
}
