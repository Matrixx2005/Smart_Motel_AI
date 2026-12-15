import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../shared/widgets/status_chip.dart';
import '../../domain/tenant_portal_data.dart';
import '../../domain/tenant_invoice_timing.dart';
import '../../../billing/domain/payment_info.dart';
import 'tenant_invoice_dialog.dart';
import 'tenant_portal_invoice_comparison.dart';
import 'tenant_portal_contract_summary.dart' show fmtDate;

/// Mục "Hóa đơn" của kết quả tra cứu — tách riêng để sửa cách hiển
/// thị hóa đơn/điện nước không ảnh hưởng phần thông tin hợp đồng hay
/// phần gửi yêu cầu.
///
/// Khi chủ trọ đã TẮT "Hiện hóa đơn & tiền điện nước"
/// ([showBilling] = false), [invoices] luôn là `[]` (RPC không trả về
/// dữ liệu, không phải do lọc ở đây) — hiện thông báo giải thích thay
/// vì nói "chưa có hóa đơn nào" (dễ hiểu lầm là nhà trọ chưa xuất hóa
/// đơn, trong khi thực ra chủ trọ chỉ đang ẩn mục này).
enum TenantInvoiceFilter { all, unpaid, upcoming, paid }

class TenantPortalInvoicesSection extends StatefulWidget {
  const TenantPortalInvoicesSection({
    super.key,
    required this.invoices,
    required this.showBilling,
    this.roomCode = '',
    this.propertyName = '',
    this.propertyAddress,
    this.tenantNames,
    this.payment,
    this.occupantCount = 1,
    this.showTitle = true,
    this.onChanged,
  });

  final List<TenantPortalInvoice> invoices;
  final bool showBilling;
  final String roomCode;
  final String propertyName;
  final String? propertyAddress;
  final String? tenantNames;
  final PaymentInfo? payment;
  final int occupantCount;
  final bool showTitle;
  final VoidCallback? onChanged;

  @override
  State<TenantPortalInvoicesSection> createState() =>
      _TenantPortalInvoicesSectionState();
}

class _TenantPortalInvoicesSectionState
    extends State<TenantPortalInvoicesSection> {
  TenantInvoiceFilter _filter = TenantInvoiceFilter.all;

  Future<void> _openInvoice(TenantPortalInvoice invoice,
      {bool payment = false}) async {
    await showDialog<void>(
      context: context,
      builder: (_) => TenantInvoiceDialog(
        invoice: invoice,
        initialBankTransfer: payment,
        roomCode: widget.roomCode,
        propertyName: widget.propertyName,
        propertyAddress: widget.propertyAddress,
        tenantNames: widget.tenantNames,
        payment: widget.payment,
        occupantCount: widget.occupantCount,
        showReceipts: !{'draft', 'void'}.contains(invoice.status.dbValue),
      ),
    );
    if (mounted) widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final invoices = widget.invoices.where((i) => i.isPublished).toList()
      ..sort((a, b) => compareTenantInvoices(a, b, now));
    final unpaid = invoices.where((i) => i.remaining > 0).toList();
    final paid = invoices.where((i) => i.remaining <= 0).toList();
    final upcoming = unpaid
        .where((i) => i.timing(now) == TenantInvoiceTiming.upcoming)
        .toList();
    final due = unpaid
        .where((i) => {
              TenantInvoiceTiming.overdue,
              TenantInvoiceTiming.dueToday
            }.contains(i.timing(now)))
        .toList();
    final undated = unpaid
        .where((i) => i.timing(now) == TenantInvoiceTiming.undated)
        .length;
    final visible = switch (_filter) {
      TenantInvoiceFilter.all => invoices,
      TenantInvoiceFilter.unpaid => unpaid,
      TenantInvoiceFilter.paid => paid,
      TenantInvoiceFilter.upcoming => upcoming,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showTitle) ...[
          Text('Hóa đơn', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
        ],
        if (!widget.showBilling)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'Chủ nhà trọ không công khai hóa đơn/tiền điện nước ở đây. '
              'Vui lòng liên hệ trực tiếp chủ nhà trọ để biết chi tiết.',
              style: TextStyle(color: context.colors.textSecondary),
            ),
          )
        else ...[
          Text('Hóa đơn và thanh toán',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          TenantPortalInvoiceComparison(invoices: invoices),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (context, constraints) {
            final width = constraints.maxWidth >= 660
                ? (constraints.maxWidth - 24) / 3
                : constraints.maxWidth;
            return Wrap(spacing: 12, runSpacing: 8, children: [
              for (final item in [
                ('Tổng chưa thanh toán', unpaid),
                ('Đến hạn & quá hạn', due),
                ('Chưa đến hạn · Có thể trả sớm', upcoming),
              ])
                SizedBox(
                    width: constraints.maxWidth >= 660
                        ? width
                        : item.$1 == 'Tổng chưa thanh toán' ||
                                constraints.maxWidth < 300
                            ? constraints.maxWidth
                            : (constraints.maxWidth - 12) / 2,
                    child: Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(item.$1),
                                  const SizedBox(height: 6),
                                  Text(
                                      formatCurrency(item.$2.fold<int>(
                                          0, (sum, i) => sum + i.remaining)),
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge),
                                  Text('${item.$2.length} hóa đơn'),
                                ])))),
            ]);
          }),
          if (undated > 0)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                    '$undated hóa đơn chưa có hạn thanh toán; có thể thanh toán hoặc liên hệ chủ trọ để xác nhận thời hạn.')),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final entry in [
              (TenantInvoiceFilter.all, 'Tất cả', invoices.length),
              (TenantInvoiceFilter.unpaid, 'Chưa thanh toán', unpaid.length),
              (TenantInvoiceFilter.upcoming, 'Chưa đến hạn', upcoming.length),
              (TenantInvoiceFilter.paid, 'Đã thanh toán', paid.length),
            ])
              ChoiceChip(
                label: Text('${entry.$2} (${entry.$3})'),
                selected: _filter == entry.$1,
                onSelected: (_) => setState(() => _filter = entry.$1),
              ),
          ]),
          const SizedBox(height: 12),
          if (invoices.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                  'Bạn có thể thanh toán sớm các hóa đơn đã phát hành, kể cả kỳ sắp tới. Chọn Thanh toán sớm hoặc Thanh toán / Gửi minh chứng để xem QR và gửi biên lai. Chủ trọ sẽ kiểm tra và xác nhận số tiền đã nhận.'),
            ),
          if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                  invoices.isEmpty
                      ? 'Chưa có hóa đơn nào.'
                      : _filter == TenantInvoiceFilter.unpaid
                          ? 'Bạn đã thanh toán hết các hóa đơn.'
                          : _filter == TenantInvoiceFilter.upcoming
                              ? 'Không có hóa đơn chưa đến hạn.'
                              : 'Chưa có hóa đơn đã thanh toán.',
                  style: TextStyle(color: context.colors.textSecondary)),
            )
          else
            ...visible.map((inv) => _TenantInvoiceCard(
                  key: ValueKey(inv.id),
                  invoice: inv,
                  now: now,
                  onOpen: () => _openInvoice(inv),
                  onPay: () => _openInvoice(inv, payment: true),
                )),
        ],
      ],
    );
  }
}

class _TenantInvoiceCard extends StatelessWidget {
  const _TenantInvoiceCard(
      {super.key,
      required this.invoice,
      required this.onOpen,
      required this.onPay,
      required this.now});

  final TenantPortalInvoice invoice;
  final VoidCallback onOpen, onPay;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final timing = invoice.timing(now);
    final timingColor = switch (timing) {
      TenantInvoiceTiming.overdue => AppSemanticColor.danger,
      TenantInvoiceTiming.dueToday => AppSemanticColor.warning,
      TenantInvoiceTiming.upcoming => AppSemanticColor.info,
      TenantInvoiceTiming.paid => AppSemanticColor.success,
      _ => AppSemanticColor.neutral,
    };
    final statusColor = switch (invoice.status.dbValue) {
      'paid' => AppSemanticColor.success,
      'overdue' => AppSemanticColor.danger,
      'partially_paid' => AppSemanticColor.warning,
      'void' => AppSemanticColor.neutral,
      'issued' => AppSemanticColor.info,
      _ => AppSemanticColor.neutral,
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ExpansionTile(
          title: Text(
            'Tháng ${invoice.periodMonth.month}/${invoice.periodMonth.year}  •  ${formatCurrency(invoice.total)}',
          ),
          subtitle: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              StatusChip(
                  label: invoice.paymentTimingLabel(now), color: timingColor),
              if (invoice.status.dbValue == 'partially_paid')
                StatusChip(label: invoice.status.label, color: statusColor),
              if (invoice.dueDate != null)
                Text('Hạn: ${fmtDate(invoice.dueDate)}'),
              Text('Còn lại: ${formatCurrency(invoice.remaining)}'),
            ],
          ),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final item in invoice.items)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(child: Text(item.description)),
                          Text(formatCurrency(item.amount)),
                        ],
                      ),
                    ),
                  const Divider(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Tổng cộng',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      Text(formatCurrency(invoice.total),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ],
                  ),
                  if (invoice.previousBalance > 0)
                    Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                            'Nợ các hóa đơn trước tại lúc lập: ${formatCurrency(invoice.previousBalance)}. Thanh toán ở từng hóa đơn gốc; không cộng vào tiền kỳ này.',
                            style: const TextStyle(fontSize: 12))),
                  if (invoice.dueDate != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Hạn thanh toán: ${fmtDate(invoice.dueDate)}',
                        style: TextStyle(
                            color: context.colors.textSecondary, fontSize: 12),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Đã thanh toán: ${formatCurrency(invoice.paidAmount)}',
                      style: TextStyle(
                          color: context.colors.textSecondary, fontSize: 12),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton.icon(
                      onPressed: onOpen,
                      icon: const Icon(AppIcons.receiptLong),
                      label: const Text('Xem hóa đơn'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Align(
            alignment: Alignment.centerRight,
            child: invoice.remaining > 0
                ? FilledButton.icon(
                    onPressed: onPay,
                    icon: const Icon(AppIcons.qrCode2),
                    label: Text(timing == TenantInvoiceTiming.upcoming
                        ? 'Thanh toán sớm'
                        : 'Thanh toán / Gửi minh chứng'),
                  )
                : OutlinedButton.icon(
                    onPressed: onOpen,
                    icon: const Icon(AppIcons.receiptLong),
                    label: const Text('Xem hóa đơn đã thanh toán'),
                  ),
          ),
        ),
      ]),
    );
  }
}
