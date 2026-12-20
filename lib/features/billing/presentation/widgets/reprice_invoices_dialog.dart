import 'package:flutter/material.dart';

import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../domain/meter_correction.dart';
import '../../domain/meter_type.dart';

String _month(DateTime d) => 'T${d.month}/${d.year}';

/// Sau khi đổi đơn giá: liệt kê hóa đơn đã lập còn tính theo giá cũ và hỏi có
/// tính lại không. Trả về `true` khi chủ trọ chọn tính lại.
Future<bool> showRepriceInvoicesDialog(
  BuildContext context, {
  required List<RepriceInvoice> invoices,
  required DateTime from,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) {
      final muted =
          TextStyle(color: context.colors.textSecondary, fontSize: 12);
      final updatable = invoices.where((i) => !i.blocked).length;
      return AlertDialog(
        title: Row(children: [
          Icon(AppIcons.receiptLong, color: context.colors.warning),
          const SizedBox(width: 10),
          const Expanded(child: Text('Hóa đơn đang tính giá cũ')),
        ]),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                    '${invoices.length} hóa đơn từ kỳ ${_month(from)} đã lập '
                    'theo đơn giá cũ. Tính lại theo giá mới? Khoản đã thu giữ '
                    'nguyên; người thuê thấy số tiền mới ngay.',
                    style: const TextStyle(fontSize: 13)),
                const SizedBox(height: 12),
                for (final inv in invoices)
                  Container(
                    key: ValueKey('reprice-${inv.invoiceId}'),
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: inv.blocked ? context.colors.neutralBg : null,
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
                                '${_month(inv.periodMonth)}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)),
                          ),
                          Text(
                              inv.difference >= 0
                                  ? '+${formatCurrency(inv.difference)}'
                                  : '−${formatCurrency(-inv.difference)}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                        ]),
                        const SizedBox(height: 4),
                        for (final l in inv.lines)
                          Text(
                              '${l.type == MeterType.electricity ? 'Điện' : 'Nước'}: '
                              '${formatCurrency(l.oldPrice)} → '
                              '${formatCurrency(l.newPrice)}/${l.type.unit}',
                              style: muted),
                        Text(
                            'Tổng ${formatCurrency(inv.oldTotal)} → '
                            '${formatCurrency(inv.newTotal)}',
                            style: muted),
                        if (inv.blocked)
                          Text(
                              'Không tính lại được: đã thu '
                              '${formatCurrency(inv.paidAmount)}, nhiều hơn '
                              'tổng mới.',
                              style: TextStyle(
                                  color: context.colors.danger, fontSize: 12)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Giữ giá cũ')),
          FilledButton(
              key: const ValueKey('reprice-apply'),
              onPressed:
                  updatable == 0 ? null : () => Navigator.pop(context, true),
              child: Text('Tính lại $updatable hóa đơn')),
        ],
      );
    },
  );
  return ok == true;
}
