import '../../../core/utils/money_input.dart';
import 'invoice_receipts_dialog.dart';
import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../core/utils/user_error.dart';
import '../../../shared/widgets/workspace_app_bar.dart';
import '../../../core/utils/operation_identity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/db_error_translator.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../members/application/member_providers.dart';
import '../../properties/application/property_providers.dart';
import '../../properties/domain/property.dart';
import '../../payments/application/payment_providers.dart';
import '../../payments/domain/payment.dart';
import '../../tenants/application/contract_providers.dart';
import '../../tenants/domain/contract.dart';
import '../application/billing_providers.dart';
import '../application/payment_info_providers.dart';
import '../domain/payment_info.dart';
import '../data/invoice_html_builder.dart';
import '../data/invoice_print.dart';
import '../domain/invoice.dart';
import '../domain/meter_type.dart';
import '../domain/property_rate.dart';
import 'meter_entry_tab.dart';
import 'meter_stats_tab.dart';
import 'widgets/meter_correction_dialog.dart';
import 'widgets/missing_meter_lines_notice.dart';
import 'widgets/reprice_invoices_dialog.dart';

String _periodLabel(DateTime period) => 'Tháng ${period.month}/${period.year}';

/// Trang "Điện nước & Hóa đơn": chọn kỳ (tháng) bằng mũi tên qua lại,
/// dùng chung cho cả 2 tab — "Nhập chỉ số" (ghi chỉ số điện/nước từng
/// phòng) và "Hóa đơn" (tạo hóa đơn cho cả nhà trọ theo kỳ đã chọn,
/// xem danh sách hóa đơn).
class BillingPage extends ConsumerStatefulWidget {
  const BillingPage({super.key});

  @override
  ConsumerState<BillingPage> createState() => _BillingPageState();
}

class _BillingPageState extends ConsumerState<BillingPage> {
  late DateTime _period = normalizePeriod(DateTime.now());

  void _changeMonth(int delta) {
    setState(() => _period =
        normalizePeriod(DateTime(_period.year, _period.month + delta, 1)));
  }

  @override
  Widget build(BuildContext context) {
    final property = ref.watch(currentPropertyProvider);

    if (property == null) {
      return Scaffold(
        appBar: const WorkspaceAppBar(title: Text('Điện nước & Hóa đơn')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Bạn cần tạo nhà trọ trước khi lập hóa đơn.'),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => context.go('/dashboard'),
                  child: const Text('Về trang tổng quan'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final canManage = ref.watch(canManageProvider);
    final waterMetered =
        property.waterBillingMethod == WaterBillingMethod.perM3;
    void openSettings() => showDialog(
          context: context,
          builder: (_) =>
              _BillingSettingsDialog(property: property, period: _period),
        );

    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: WorkspaceAppBar(
          title: const Text('Điện nước & Hóa đơn'),
          actions: canManage
              ? [
                  IconButton(
                    icon: const Icon(AppIcons.settings),
                    tooltip: 'Cài đặt giá điện/nước',
                    onPressed: openSettings,
                  ),
                ]
              : null,
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(icon: Icon(AppIcons.bolt, size: 18), text: 'Điện'),
              Tab(icon: Icon(AppIcons.waterDrop, size: 18), text: 'Nước'),
              Tab(icon: Icon(AppIcons.insights, size: 18), text: 'Thống kê'),
              Tab(icon: Icon(AppIcons.receiptLong, size: 18), text: 'Hóa đơn'),
              Tab(icon: Icon(AppIcons.savings, size: 18), text: 'Công nợ'),
            ],
          ),
        ),
        body: Column(
          children: [
            Material(
              color: context.colors.neutralBg,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      icon: const Icon(AppIcons.chevronLeft),
                      onPressed: () => _changeMonth(-1),
                    ),
                    SizedBox(
                      width: 140,
                      child: Text(
                        _periodLabel(_period),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(AppIcons.chevronRight),
                      onPressed: () => _changeMonth(1),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  MeterEntryTab(
                    key: ValueKey('electricity/$_period'),
                    type: MeterType.electricity,
                    period: _period,
                    rate: ref
                        .watch(currentElectricityRateProvider(_period))
                        .valueOrNull
                        ?.unitPrice,
                  ),
                  waterMetered
                      ? MeterEntryTab(
                          key: ValueKey('water/$_period'),
                          type: MeterType.water,
                          period: _period,
                          rate: ref
                              .watch(currentWaterRateProvider(_period))
                              .valueOrNull
                              ?.unitPrice,
                        )
                      : _WaterNotMetered(
                          property: property,
                          onOpenSettings: canManage ? openSettings : null),
                  MeterStatsTab(period: _period, showWater: waterMetered),
                  _InvoicesTab(property: property, period: _period),
                  _DebtTab(period: _period),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Tab Nước khi nhà trọ không tính theo đồng hồ
// ---------------------------------------------------------------------------

class _WaterNotMetered extends StatelessWidget {
  const _WaterNotMetered({required this.property, this.onOpenSettings});
  final Property property;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final method = switch (property.waterBillingMethod) {
      WaterBillingMethod.perPerson =>
        'theo số người (${formatCurrency(property.waterPricePerPerson ?? 0)}/người/tháng)',
      WaterBillingMethod.flatPerRoom =>
        'khoán theo phòng (${formatCurrency(property.waterFlatPrice ?? 0)}/phòng/tháng)',
      WaterBillingMethod.perM3 => 'theo đồng hồ',
    };
    return EmptyState(
      icon: AppIcons.waterDrop,
      title: 'Không cần nhập chỉ số nước',
      message: 'Nhà trọ đang tính tiền nước $method, hóa đơn tự tính khi lập. '
          'Muốn ghi đồng hồ nước từng phòng, đổi cách tính sang "theo m³".',
      actionLabel: onOpenSettings == null ? null : 'Đổi cách tính nước',
      onAction: onOpenSettings,
    );
  }
}

// ---------------------------------------------------------------------------
// Tab 2: Hóa đơn
// ---------------------------------------------------------------------------

class _InvoicesTab extends ConsumerStatefulWidget {
  const _InvoicesTab({required this.property, required this.period});

  final Property property;
  final DateTime period;

  @override
  ConsumerState<_InvoicesTab> createState() => _InvoicesTabState();
}

class _InvoicesTabState extends ConsumerState<_InvoicesTab> {
  bool _generating = false;

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final results =
          await ref.read(billingRepositoryProvider).generateInvoicesForPeriod(
                property: widget.property,
                periodMonth: widget.period,
              );
      ref.invalidate(invoicesForPeriodProvider(widget.period));
      ref.invalidate(meterSheetProvider(widget.period));
      ref.invalidate(missingMeterLinesProvider);
      if (mounted) {
        await showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Kết quả tạo hóa đơn'),
            content: SizedBox(
              width: 420,
              child: ListView(
                shrinkWrap: true,
                children: results
                    .map((r) => ListTile(
                          leading: Icon(
                            r.success ? AppIcons.checkCircle : AppIcons.error,
                            color: r.success
                                ? context.colors.success
                                : context.colors.danger,
                          ),
                          title: Text('Phòng ${r.roomCode}'),
                          subtitle: Text(r.message),
                          dense: true,
                        ))
                    .toList(),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Đóng')),
            ],
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(translateDbError(error))));
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  void _onInvoicesChanged() {
    ref.invalidate(invoicesForPeriodProvider(widget.period));
    ref.invalidate(dashboardStatsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final invoicesAsync = ref.watch(invoicesForPeriodProvider(widget.period));
    final canManage = ref.watch(canManageProvider);

    return Scaffold(
      floatingActionButton: canManage
          ? FloatingActionButton.extended(
              onPressed: _generating ? null : _generate,
              icon: _generating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(AppIcons.receiptLong),
              label: Text(
                  _generating ? 'Đang tạo...' : 'Tạo hóa đơn cho cả nhà trọ'),
            )
          : null,
      body: Column(children: [
        const MissingMeterLinesNotice(),
        Expanded(
            child: invoicesAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text(userErrorMessage(e))),
          data: (invoices) {
            if (invoices.isEmpty) {
              return const EmptyState(
                icon: AppIcons.receiptLong,
                title: 'Chưa có hóa đơn nào trong tháng này',
                message:
                    'Bấm "Tạo hóa đơn cho cả nhà trọ" để tạo tự động từ chỉ số đã nhập.',
              );
            }
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
              itemCount: invoices.length,
              itemBuilder: (context, index) => _InvoiceCard(
                  invoice: invoices[index], onChanged: _onInvoicesChanged),
            );
          },
        )),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Tab 3: Công nợ (mọi hóa đơn chưa thanh toán xong, không giới hạn kỳ)
// ---------------------------------------------------------------------------

class _DebtTab extends ConsumerWidget {
  const _DebtTab({required this.period});
  final DateTime period;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final outstandingAsync =
        ref.watch(outstandingInvoicesForPeriodProvider(period));

    return outstandingAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text(userErrorMessage(e))),
      data: (invoices) {
        if (invoices.isEmpty) {
          return EmptyState(
            icon: AppIcons.checkCircle,
            title:
                'Không có công nợ trong ${_periodLabel(period).toLowerCase()}',
            message: 'Kỳ này chưa có hóa đơn cần thu thêm.',
          );
        }
        final total = invoices.fold<int>(0, (sum, inv) => sum + inv.remaining);
        return Column(
          children: [
            Container(
              width: double.infinity,
              color: context.colors.dangerBg,
              padding: const EdgeInsets.all(16),
              child: Text(
                'Công nợ ${period.month}/${period.year}: ${formatCurrency(total)}  (${invoices.length} hóa đơn)',
                style: TextStyle(
                    fontWeight: FontWeight.bold, color: context.colors.danger),
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: invoices.length,
                itemBuilder: (context, index) => _InvoiceCard(
                  invoice: invoices[index],
                  showPeriod: true,
                  onChanged: () {
                    ref.invalidate(invoicesForPeriodProvider(period));
                    ref.invalidate(outstandingInvoicesProvider);
                    ref.invalidate(dashboardStatsProvider);
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Thẻ hóa đơn dùng chung (tab Hóa đơn + tab Công nợ): chi tiết dòng,
// lịch sử thanh toán, nút ghi nhận thanh toán, nút xóa hóa đơn.
// ---------------------------------------------------------------------------

class _InvoiceCard extends ConsumerWidget {
  const _InvoiceCard(
      {required this.invoice,
      required this.onChanged,
      this.showPeriod = false});

  final InvoiceView invoice;
  final VoidCallback onChanged;
  final bool showPeriod;

  /// Dòng tiền điện/nước tính từ chỉ số đồng hồ (có "số đầu → số cuối").
  static MeterType? meterTypeOf(InvoiceItem item) => switch (item.itemType) {
        InvoiceItemType.electricity when item.description.contains('→') =>
          MeterType.electricity,
        InvoiceItemType.water when item.description.contains('→') =>
          MeterType.water,
        _ => null,
      };

  Future<void> _correctMeter(
      BuildContext context, WidgetRef ref, MeterType type) async {
    final property = ref.read(currentPropertyProvider);
    if (property == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final rows = await ref.read(billingRepositoryProvider).fetchMeterSheet(
          propertyId: property.id, periodMonth: invoice.periodMonth);
      final row = rows.where((r) => r.roomId == invoice.roomId).firstOrNull;
      final cell = row?.cell(type);
      if (!context.mounted) return;
      if (row == null || cell == null || cell.currentValue == null) {
        messenger.showSnackBar(const SnackBar(
            content: Text('Chưa tìm thấy chỉ số kỳ này của phòng.')));
        return;
      }
      final saved = await showMeterCorrectionDialog(context,
          roomId: row.roomId,
          roomCode: row.roomCode,
          type: type,
          period: invoice.periodMonth,
          cell: cell);
      if (saved) onChanged();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(userErrorMessage(e))));
    }
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Xóa hóa đơn phòng ${invoice.roomCode}?'),
        content: const Text(
            'Hành động này không thể hoàn tác (kể cả lịch sử thanh toán đi kèm).'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Hủy')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style:
                FilledButton.styleFrom(backgroundColor: context.colors.danger),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await ref.read(billingRepositoryProvider).deleteInvoice(invoice.id);
      onChanged();
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(translateDbError(error))));
      }
    }
  }

  /// Xuất hóa đơn ra HTML in được rồi mở tab mới + gọi lệnh in của
  /// trình duyệt (xem `invoice_html_builder.dart`/`invoice_print.dart`
  /// — người dùng chọn "Lưu dưới dạng PDF" ngay trong hộp thoại in).
  Future<void> _printInvoice(BuildContext context, WidgetRef ref) async {
    final property = ref.read(currentPropertyProvider);
    if (property == null) return;

    final contracts = ref.read(contractsProvider).valueOrNull;
    ContractView? contract;
    if (contracts != null) {
      for (final c in contracts) {
        if (c.id == invoice.contractId) {
          contract = c;
          break;
        }
      }
    }
    final tenantNames = (contract != null && contract.tenants.isNotEmpty)
        ? contract.tenantNamesDisplay
        : null;

    PaymentInfo? payment;
    try {
      payment = await ref.read(paymentInfoProvider(property.id).future);
    } catch (_) {
      payment = null; // thiếu thông tin thanh toán không được chặn việc in
    }
    final html = buildInvoiceHtml(
        invoice: invoice,
        property: property,
        tenantNames: tenantNames,
        payment: payment);
    final ok = printInvoiceHtml(html);

    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Không thể mở tab in hóa đơn — có thể trình duyệt đang chặn pop-up, hoặc thao tác này chỉ hỗ trợ trên phiên bản web.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canManage = ref.watch(canManageProvider);
    final isOwner = ref.watch(isOwnerProvider);
    final isSettled = invoice.status == InvoiceStatus.paid ||
        invoice.status == InvoiceStatus.void_;
    final statusColor = switch (invoice.status) {
      InvoiceStatus.paid => AppSemanticColor.success,
      InvoiceStatus.overdue => AppSemanticColor.danger,
      InvoiceStatus.partiallyPaid => AppSemanticColor.warning,
      InvoiceStatus.void_ => AppSemanticColor.neutral,
      InvoiceStatus.issued => AppSemanticColor.info,
      InvoiceStatus.draft => AppSemanticColor.neutral,
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        title: Text(
          'Phòng ${invoice.roomCode}  •  ${formatCurrency(invoice.total)}'
          '${showPeriod ? '  (${_periodLabel(invoice.periodMonth)})' : ''}',
        ),
        subtitle: Row(
          children: [
            StatusChip(label: invoice.status.label, color: statusColor),
            const SizedBox(width: 8),
            Text('Còn lại: ${formatCurrency(invoice.remaining)}'),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(AppIcons.print),
              tooltip: 'In / Xuất PDF hóa đơn',
              onPressed: () => _printInvoice(context, ref),
            ),
            if (canManage)
              IconButton(
                icon: const Icon(AppIcons.delete),
                tooltip: 'Xóa hóa đơn',
                onPressed: () => _confirmDelete(context, ref),
              ),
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
                        if (isOwner &&
                            invoice.status != InvoiceStatus.void_ &&
                            meterTypeOf(item) != null)
                          IconButton(
                            key: ValueKey(
                                'invoice-meter-edit-${invoice.id}-${item.itemType.dbValue}'),
                            tooltip: 'Mở khóa và sửa chỉ số',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(AppIcons.edit,
                                size: 16, color: context.colors.warning),
                            onPressed: () =>
                                _correctMeter(context, ref, meterTypeOf(item)!),
                          ),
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
                      'Hạn thanh toán: ${invoice.dueDate!.day}/${invoice.dueDate!.month}/${invoice.dueDate!.year}',
                      style: TextStyle(
                          color: context.colors.textSecondary, fontSize: 12),
                    ),
                  ),
                const Divider(height: 24),
                Text('Lịch sử thanh toán',
                    style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                Builder(builder: (context) {
                  final paymentsAsync =
                      ref.watch(paymentsForInvoiceProvider(invoice.id));
                  return paymentsAsync.when(
                    loading: () => const LinearProgressIndicator(),
                    error: (e, _) => Text(userErrorMessage(e)),
                    data: (payments) {
                      if (payments.isEmpty) {
                        return Text('Chưa có khoản thanh toán nào.',
                            style: TextStyle(
                                color: context.colors.textSecondary,
                                fontSize: 13));
                      }
                      return Column(
                        children: payments
                            .map((p) => _PaymentRow(
                                payment: p,
                                invoice: invoice,
                                onChanged: onChanged))
                            .toList(),
                      );
                    },
                  );
                }),
                if (canManage)
                  OutlinedButton.icon(
                    onPressed: () => showDialog<void>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => InvoiceReceiptsDialog(
                        invoiceId: invoice.id,
                        remaining: invoice.remaining,
                        manage: true,
                        onChanged: () {
                          ref.invalidate(
                              paymentsForInvoiceProvider(invoice.id));
                          onChanged();
                        },
                      ),
                    ),
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('Đối soát biên lai'),
                  ),
                if (!isSettled) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed: () => showDialog(
                        context: context,
                        builder: (_) => _RecordPaymentDialog(
                            invoice: invoice, onChanged: onChanged),
                      ),
                      icon: const Icon(AppIcons.payments),
                      label: const Text('Ghi nhận thanh toán'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PaymentRow extends ConsumerWidget {
  const _PaymentRow(
      {required this.payment, required this.invoice, required this.onChanged});

  final Payment payment;
  final InvoiceView invoice;
  final VoidCallback onChanged;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa khoản thanh toán này?'),
        content: Text(
            'Số tiền ${formatCurrency(payment.amount)} sẽ bị gỡ khỏi hóa đơn.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Hủy')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style:
                FilledButton.styleFrom(backgroundColor: context.colors.danger),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await ref.read(paymentRepositoryProvider).deletePayment(payment.id);
      ref.invalidate(paymentsForInvoiceProvider(invoice.id));
      onChanged();
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(translateDbError(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canManage = ref.watch(canManageProvider);
    final d = payment.paidAt.toLocal();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${d.day}/${d.month}/${d.year} — ${payment.method.label}'
              '${payment.reference != null && payment.reference!.isNotEmpty ? ' (${payment.reference})' : ''}',
              style: const TextStyle(fontSize: 13),
            ),
          ),
          Text(formatCurrency(payment.amount),
              style: const TextStyle(fontSize: 13)),
          if (canManage)
            IconButton(
              icon: const Icon(AppIcons.close, size: 16),
              tooltip: 'Xóa',
              visualDensity: VisualDensity.compact,
              onPressed: () => _delete(context, ref),
            ),
        ],
      ),
    );
  }
}

class _RecordPaymentDialog extends ConsumerStatefulWidget {
  const _RecordPaymentDialog({required this.invoice, required this.onChanged});

  final InvoiceView invoice;
  final VoidCallback onChanged;

  @override
  ConsumerState<_RecordPaymentDialog> createState() =>
      _RecordPaymentDialogState();
}

class _RecordPaymentDialogState extends ConsumerState<_RecordPaymentDialog> {
  late final _amountCtrl =
      TextEditingController(text: formatMoneyInput(widget.invoice.remaining));
  final _referenceCtrl = TextEditingController();
  PaymentMethod _method = PaymentMethod.cash;
  DateTime _paidAt = DateTime.now();
  bool _saving = false;
  final _operation = OperationIdentity();

  @override
  void dispose() {
    _amountCtrl.dispose();
    _referenceCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final amount = parseMoney(_amountCtrl.text);
    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Số tiền không hợp lệ.')));
      return;
    }

    setState(() => _saving = true);
    try {
      await ref.read(paymentRepositoryProvider).recordInvoicePayment(
            requestId: _operation.forPayload([
              widget.invoice.id,
              amount,
              _method.dbValue,
              _paidAt.toUtc().toIso8601String(),
              _referenceCtrl.text.trim()
            ]),
            invoiceId: widget.invoice.id,
            contractId: widget.invoice.contractId,
            amount: amount,
            method: _method,
            paidAt: _paidAt,
            reference: _referenceCtrl.text.trim().isEmpty
                ? null
                : _referenceCtrl.text.trim(),
          );
      ref.invalidate(paymentsForInvoiceProvider(widget.invoice.id));
      widget.onChanged();
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(translateDbError(error))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Ghi nhận thanh toán — phòng ${widget.invoice.roomCode}'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Còn lại: ${formatCurrency(widget.invoice.remaining)}',
                style: TextStyle(color: context.colors.textSecondary)),
            const SizedBox(height: 12),
            TextField(
              controller: _amountCtrl,
              inputFormatters: const [MoneyInputFormatter()],
              enabled: !_saving,
              decoration: const InputDecoration(labelText: 'Số tiền (đ) *'),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<PaymentMethod>(
              initialValue: _method,
              decoration: const InputDecoration(labelText: 'Hình thức'),
              items: PaymentMethod.values
                  .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
                  .toList(),
              onChanged: _saving ? null : (v) => setState(() => _method = v!),
            ),
            const SizedBox(height: 12),
            InkWell(
              onTap: _saving
                  ? null
                  : () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _paidAt,
                        firstDate:
                            DateTime.now().subtract(const Duration(days: 365)),
                        lastDate: DateTime.now().add(const Duration(days: 30)),
                      );
                      if (picked != null) setState(() => _paidAt = picked);
                    },
              child: InputDecorator(
                decoration: const InputDecoration(
                    labelText: 'Ngày trả', border: OutlineInputBorder()),
                child: Text('${_paidAt.day}/${_paidAt.month}/${_paidAt.year}'),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _referenceCtrl,
              enabled: !_saving,
              decoration: const InputDecoration(
                  labelText: 'Ghi chú / mã giao dịch (không bắt buộc)'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Lưu'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Dialog cài đặt giá điện / nước / cách tính nước
// ---------------------------------------------------------------------------

class _BillingSettingsDialog extends ConsumerStatefulWidget {
  const _BillingSettingsDialog({required this.property, required this.period});

  final Property property;
  final DateTime period;

  @override
  ConsumerState<_BillingSettingsDialog> createState() =>
      _BillingSettingsDialogState();
}

class _BillingSettingsDialogState
    extends ConsumerState<_BillingSettingsDialog> {
  late WaterBillingMethod _method = widget.property.waterBillingMethod;
  late final _elecPriceCtrl = TextEditingController();
  late final _waterPriceCtrl = TextEditingController();
  late final _waterPerPersonCtrl = TextEditingController(
      text: formatMoneyInput(widget.property.waterPricePerPerson));
  late final _waterFlatCtrl = TextEditingController(
      text: formatMoneyInput(widget.property.waterFlatPrice));
  bool _saving = false;
  String? _error;
  late DateTime _effectiveFrom = widget.period;

  /// Kỳ mà ô đơn giá đang hiện giá của nó; người dùng gõ tay thì không ghi đè.
  DateTime? _elecFilledFor, _waterFilledFor;
  bool _elecEdited = false, _waterEdited = false;

  /// Điền sẵn giá đang áp dụng cho kỳ đã chọn, để sửa lại giá thấy ngay số cũ.
  void _prefill(PropertyRate? rate, TextEditingController c, bool edited,
      DateTime? filledFor, void Function(DateTime) mark) {
    if (edited || filledFor == _effectiveFrom) return;
    c.text = formatMoneyInput(rate?.unitPrice);
    mark(_effectiveFrom);
  }

  @override
  void dispose() {
    _elecPriceCtrl.dispose();
    _waterPriceCtrl.dispose();
    _waterPerPersonCtrl.dispose();
    _waterFlatCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final fields = [
      _elecPriceCtrl,
      _waterPriceCtrl,
      _waterPerPersonCtrl,
      _waterFlatCtrl
    ];
    if (fields
        .any((c) => c.text.trim().isNotEmpty && parseMoney(c.text) == null)) {
      setState(
          () => _error = 'Đơn giá phải là số nguyên không âm, ví dụ 3.500.');
      return;
    }
    int? amount(TextEditingController c) => parseMoney(c.text);
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      // Chỉ thêm mức giá mới khi khác giá đang áp dụng cho kỳ đó, để lưu
      // lại cấu hình nước không sinh thêm dòng giá trùng.
      final elecCurrent = ref
          .read(currentElectricityRateProvider(_effectiveFrom))
          .valueOrNull
          ?.unitPrice;
      final waterCurrent = ref
          .read(currentWaterRateProvider(_effectiveFrom))
          .valueOrNull
          ?.unitPrice;
      final elec = amount(_elecPriceCtrl);
      final water =
          _method == WaterBillingMethod.perM3 ? amount(_waterPriceCtrl) : null;

      await ref.read(billingRepositoryProvider).saveBillingSettings(
          propertyId: widget.property.id,
          method: _method,
          effectiveFrom: _effectiveFrom,
          electricityPrice: elec == elecCurrent ? null : elec,
          waterPrice: water == waterCurrent ? null : water,
          waterPerPerson: amount(_waterPerPersonCtrl),
          waterFlat: amount(_waterFlatCtrl));

      ref.invalidate(myPropertiesProvider);
      ref.invalidate(currentElectricityRateProvider);
      ref.invalidate(currentWaterRateProvider);
      ref.invalidate(rateHistoryProvider);
      final period = '${_effectiveFrom.month}/${_effectiveFrom.year}';
      var message = 'Đã lưu cài đặt giá áp dụng từ kỳ $period.';

      // Hóa đơn đã lập giữ giá cũ: chủ trọ được chọn tính lại theo giá mới.
      // Giá đã lưu xong; lỗi ở bước này chỉ báo lại, không giữ hộp thoại.
      if (ref.read(isOwnerProvider) && mounted) {
        try {
          final repo = ref.read(billingRepositoryProvider);
          final stale = await repo.repriceMeterInvoices(
              propertyId: widget.property.id, from: _effectiveFrom);
          if (stale.isNotEmpty && mounted) {
            // Không quay vòng chờ phía sau trong lúc chủ trọ đang chọn.
            setState(() => _saving = false);
            // ignore: use_build_context_synchronously
            final apply = await showRepriceInvoicesDialog(context,
                invoices: stale, from: _effectiveFrom);
            if (apply) {
              if (mounted) setState(() => _saving = true);
              final done = await repo.repriceMeterInvoices(
                  propertyId: widget.property.id,
                  from: _effectiveFrom,
                  apply: true);
              final updated = done.where((i) => !i.blocked).length;
              message = 'Đã lưu giá và tính lại $updated hóa đơn theo giá mới.';
              ref.invalidate(invoicesForPeriodProvider);
              ref.invalidate(outstandingInvoicesProvider);
              ref.invalidate(dashboardStatsProvider);
              ref.invalidate(revenueSeriesProvider);
              ref.invalidate(meterUsageProvider);
            } else {
              message = 'Đã lưu giá mới. ${stale.length} hóa đơn đã lập vẫn '
                  'giữ giá cũ.';
            }
          }
        } catch (error) {
          message = 'Đã lưu giá mới nhưng chưa tính lại hóa đơn đã lập: '
              '${translateDbError(error)}';
        }
      }
      if (mounted) Navigator.pop(context);
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } catch (error) {
      if (mounted) setState(() => _error = translateDbError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final elecRateAsync =
        ref.watch(currentElectricityRateProvider(_effectiveFrom));
    final waterRateAsync = ref.watch(currentWaterRateProvider(_effectiveFrom));
    if (elecRateAsync case AsyncData(:final value)) {
      _prefill(value, _elecPriceCtrl, _elecEdited, _elecFilledFor,
          (p) => _elecFilledFor = p);
    }
    if (waterRateAsync case AsyncData(:final value)) {
      _prefill(value, _waterPriceCtrl, _waterEdited, _waterFilledFor,
          (p) => _waterFilledFor = p);
    }

    return AlertDialog(
      title: const Text('Cài đặt giá điện / nước'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(AppIcons.calendarMonth),
                  title: const Text('Đơn giá đồng hồ áp dụng từ kỳ',
                      style: TextStyle(fontSize: 12)),
                  subtitle: Text(
                      '${_effectiveFrom.month}/${_effectiveFrom.year}',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  trailing: IconButton(
                      tooltip: 'Chọn kỳ áp dụng giá',
                      onPressed: _saving
                          ? null
                          : () async {
                              final picked = await showDatePicker(
                                  context: context,
                                  initialDate: _effectiveFrom,
                                  firstDate: DateTime(2000),
                                  lastDate: DateTime(2100));
                              if (picked != null && mounted) {
                                setState(() =>
                                    _effectiveFrom = normalizePeriod(picked));
                              }
                            },
                      icon: const Icon(AppIcons.editCalendar))),
              Text(
                  'Giá mới dùng khi lập hóa đơn từ kỳ này. Hóa đơn đã phát hành giữ nguyên.',
                  style: TextStyle(
                      fontSize: 11, color: context.colors.textSecondary)),
              const SizedBox(height: 16),
              Text('Tiền điện', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              Text('Tiền điện = (chỉ số mới − chỉ số cũ) × đơn giá.',
                  style: TextStyle(
                      fontSize: 12, color: context.colors.textSecondary)),
              const SizedBox(height: 8),
              elecRateAsync.when(
                loading: () => const LinearProgressIndicator(),
                error: (e, _) => Text(userErrorMessage(e)),
                data: (rate) => TextField(
                  key: const ValueKey('billing-electricity-price'),
                  controller: _elecPriceCtrl,
                  inputFormatters: const [MoneyInputFormatter()],
                  onChanged: (_) => _elecEdited = true,
                  decoration: InputDecoration(
                    labelText: 'Đơn giá điện (đ/kWh)',
                    hintText: rate != null
                        ? 'Hiện tại: ${formatCurrency(rate.unitPrice)}'
                        : 'Chưa cài',
                  ),
                  keyboardType: TextInputType.number,
                ),
              ),
              const Divider(height: 32),
              Text('Tiền nước', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              RadioGroup<WaterBillingMethod>(
                groupValue: _method,
                onChanged: (v) {
                  if (!_saving && v != null) setState(() => _method = v);
                },
                child: Column(
                    children: WaterBillingMethod.values
                        .map(
                          (m) => RadioListTile<WaterBillingMethod>(
                            value: m,
                            title: Text(m.label,
                                style: const TextStyle(fontSize: 14)),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        )
                        .toList()),
              ),
              const SizedBox(height: 8),
              if (_method == WaterBillingMethod.perM3)
                waterRateAsync.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (e, _) => Text(userErrorMessage(e)),
                  data: (rate) => TextField(
                    key: const ValueKey('billing-water-price'),
                    controller: _waterPriceCtrl,
                    inputFormatters: const [MoneyInputFormatter()],
                    onChanged: (_) => _waterEdited = true,
                    decoration: InputDecoration(
                      labelText: 'Đơn giá nước (đ/m³)',
                      hintText: rate != null
                          ? 'Hiện tại: ${formatCurrency(rate.unitPrice)}'
                          : 'Chưa cài',
                    ),
                    keyboardType: TextInputType.number,
                  ),
                )
              else if (_method == WaterBillingMethod.perPerson)
                TextField(
                  controller: _waterPerPersonCtrl,
                  inputFormatters: const [MoneyInputFormatter()],
                  decoration:
                      const InputDecoration(labelText: 'Giá nước / người (đ)'),
                  keyboardType: TextInputType.number,
                )
              else
                TextField(
                  controller: _waterFlatCtrl,
                  inputFormatters: const [MoneyInputFormatter()],
                  decoration: const InputDecoration(
                      labelText: 'Giá nước khoán / phòng (đ)'),
                  keyboardType: TextInputType.number,
                ),
              const SizedBox(height: 8),
              const _RateHistory(),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!,
                    key: const ValueKey('billing-settings-error'),
                    style: TextStyle(color: context.colors.danger)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Lưu'),
        ),
      ],
    );
  }
}

/// Các mức giá điện/nước đã dùng, mới nhất trước; đánh dấu giá đang áp dụng
/// tháng này và giá đã hẹn cho tháng sau.
class _RateHistory extends ConsumerWidget {
  const _RateHistory();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(rateHistoryProvider);
    final rows = async.valueOrNull;
    if (rows == null || rows.isEmpty) return const SizedBox.shrink();
    final now = DateTime.now();
    final thisMonth = DateTime(now.year, now.month);
    final muted = TextStyle(fontSize: 12, color: context.colors.textSecondary);
    Widget column(MeterType type) {
      final history = rateHistory(rows, type);
      if (history.isEmpty) return const SizedBox.shrink();
      final current =
          history.where((r) => !r.effectiveFrom.isAfter(thisMonth)).firstOrNull;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(type == MeterType.electricity ? 'Điện' : 'Nước (theo m³)',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          for (final r in history.take(6))
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(
                      text:
                          'Từ ${r.effectiveFrom.month}/${r.effectiveFrom.year}: '),
                  TextSpan(
                      text: '${formatCurrency(r.unitPrice)}/${type.unit}',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (identical(r, current))
                    TextSpan(
                        text: '  · đang áp dụng',
                        style: TextStyle(color: context.colors.success))
                  else if (r.effectiveFrom.isAfter(thisMonth))
                    TextSpan(
                        text: '  · sắp áp dụng',
                        style: TextStyle(color: context.colors.warning)),
                ]),
                style: const TextStyle(fontSize: 13),
              ),
            ),
        ],
      );
    }

    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: const ValueKey('rate-history'),
        tilePadding: EdgeInsets.zero,
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        expandedAlignment: Alignment.centerLeft,
        childrenPadding: const EdgeInsets.only(left: 40, bottom: 8),
        leading: const Icon(AppIcons.schedule),
        title: const Text('Lịch sử giá', style: TextStyle(fontSize: 14)),
        subtitle: Text('Hóa đơn mỗi tháng dùng giá đang áp dụng của tháng đó.',
            style: muted),
        children: [
          column(MeterType.electricity),
          const SizedBox(height: 8),
          column(MeterType.water),
        ],
      ),
    );
  }
}
