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
import '../domain/meter_reading.dart';
import '../domain/meter_type.dart';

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

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: WorkspaceAppBar(
          title: const Text('Điện nước & Hóa đơn'),
          actions: canManage
              ? [
                  IconButton(
                    icon: const Icon(AppIcons.settings),
                    tooltip: 'Cài đặt giá điện/nước',
                    onPressed: () => showDialog(
                      context: context,
                      builder: (_) => _BillingSettingsDialog(
                          property: property, period: _period),
                    ),
                  ),
                ]
              : null,
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Nhập chỉ số'),
              Tab(text: 'Hóa đơn'),
              Tab(text: 'Công nợ'),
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
                  _MeterReadingsTab(property: property, period: _period),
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
// Tab 1: Nhập chỉ số
// ---------------------------------------------------------------------------

class _MeterReadingsTab extends ConsumerWidget {
  const _MeterReadingsTab({required this.property, required this.period});

  final Property property;
  final DateTime period;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contractsAsync = ref.watch(contractsProvider);
    final readingsAsync = ref.watch(meterReadingsProvider(period));
    final showWater = property.waterBillingMethod == WaterBillingMethod.perM3;

    return contractsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text(userErrorMessage(e))),
      data: (contracts) {
        final activeRooms = contracts
            .where((c) => c.status == ContractStatus.active)
            .toList()
          ..sort((a, b) => a.roomCode.compareTo(b.roomCode));

        if (activeRooms.isEmpty) {
          return const EmptyState(
            icon: AppIcons.speed,
            title: 'Chưa có phòng nào đang cho thuê',
            message: 'Tạo hợp đồng cho thuê trước để nhập chỉ số điện/nước.',
          );
        }

        return readingsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text(userErrorMessage(e))),
          data: (readings) {
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: activeRooms.length,
              itemBuilder: (context, index) {
                final contract = activeRooms[index];
                final elecReading =
                    _find(readings, contract.roomId, MeterType.electricity);
                final waterReading = showWater
                    ? _find(readings, contract.roomId, MeterType.water)
                    : null;
                return _RoomReadingCard(
                  key: ValueKey(
                      '${contract.roomId}:${period.year}:${period.month}'),
                  roomCode: contract.roomCode,
                  roomId: contract.roomId,
                  period: period,
                  showWater: showWater,
                  currentElectricity: elecReading,
                  currentWater: waterReading,
                );
              },
            );
          },
        );
      },
    );
  }

  MeterReading? _find(
      List<MeterReading> readings, String roomId, MeterType type) {
    for (final r in readings) {
      if (r.roomId == roomId && r.meterType == type) return r;
    }
    return null;
  }
}

class _RoomReadingCard extends ConsumerStatefulWidget {
  const _RoomReadingCard({
    super.key,
    required this.roomCode,
    required this.roomId,
    required this.period,
    required this.showWater,
    this.currentElectricity,
    this.currentWater,
  });

  final String roomCode;
  final String roomId;
  final DateTime period;
  final bool showWater;
  final MeterReading? currentElectricity;
  final MeterReading? currentWater;

  @override
  ConsumerState<_RoomReadingCard> createState() => _RoomReadingCardState();
}

class _RoomReadingCardState extends ConsumerState<_RoomReadingCard> {
  late final _elecCtrl = TextEditingController(
      text: widget.currentElectricity?.readingValue.toString() ?? '');
  late final _waterCtrl = TextEditingController(
      text: widget.currentWater?.readingValue.toString() ?? '');
  bool _saving = false;

  @override
  void dispose() {
    _elecCtrl.dispose();
    _waterCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final repo = ref.read(billingRepositoryProvider);
      if (_elecCtrl.text.trim().isNotEmpty) {
        final v = double.tryParse(_elecCtrl.text.trim());
        if (v != null) {
          await repo.saveMeterReading(
            roomId: widget.roomId,
            type: MeterType.electricity,
            periodMonth: widget.period,
            value: v,
          );
        }
      }
      if (widget.showWater && _waterCtrl.text.trim().isNotEmpty) {
        final v = double.tryParse(_waterCtrl.text.trim());
        if (v != null) {
          await repo.saveMeterReading(
            roomId: widget.roomId,
            type: MeterType.water,
            periodMonth: widget.period,
            value: v,
          );
        }
      }
      ref.invalidate(meterReadingsProvider(widget.period));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Đã lưu chỉ số phòng ${widget.roomCode}.')));
      }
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
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 72,
              child: Text('Phòng ${widget.roomCode}',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _elecCtrl,
                decoration: const InputDecoration(
                    labelText: 'Chỉ số điện (kWh)', isDense: true),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
              ),
            ),
            if (widget.showWater) ...[
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _waterCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Chỉ số nước (m³)', isDense: true),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                ),
              ),
            ],
            const SizedBox(width: 12),
            _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : IconButton(
                    icon: const Icon(AppIcons.save),
                    tooltip: 'Lưu',
                    onPressed: _save),
          ],
        ),
      ),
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
      body: invoicesAsync.when(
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
      ),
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
      TextEditingController(text: widget.invoice.remaining.toString());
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
    final amount = int.tryParse(_amountCtrl.text.trim());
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
      text: widget.property.waterPricePerPerson?.toString() ?? '');
  late final _waterFlatCtrl = TextEditingController(
      text: widget.property.waterFlatPrice?.toString() ?? '');
  bool _saving = false;
  late DateTime _effectiveFrom = widget.period;

  @override
  void dispose() {
    _elecPriceCtrl.dispose();
    _waterPriceCtrl.dispose();
    _waterPerPersonCtrl.dispose();
    _waterFlatCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      int? amount(TextEditingController c) {
        if (c.text.trim().isEmpty) return null;
        final value = int.tryParse(c.text.trim());
        if (value == null || value < 0) {
          throw StateError('Đơn giá phải là số nguyên không âm.');
        }
        return value;
      }

      await ref.read(billingRepositoryProvider).saveBillingSettings(
          propertyId: widget.property.id,
          method: _method,
          effectiveFrom: _effectiveFrom,
          electricityPrice: amount(_elecPriceCtrl),
          waterPrice: amount(_waterPriceCtrl),
          waterPerPerson: amount(_waterPerPersonCtrl),
          waterFlat: amount(_waterFlatCtrl));

      ref.invalidate(myPropertiesProvider);
      ref.invalidate(currentElectricityRateProvider);
      ref.invalidate(currentWaterRateProvider);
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
    final elecRateAsync = ref.watch(currentElectricityRateProvider);
    final waterRateAsync = ref.watch(currentWaterRateProvider);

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
                  controller: _elecPriceCtrl,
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
                    controller: _waterPriceCtrl,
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
                  decoration:
                      const InputDecoration(labelText: 'Giá nước / người (đ)'),
                  keyboardType: TextInputType.number,
                )
              else
                TextField(
                  controller: _waterFlatCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Giá nước khoán / phòng (đ)'),
                  keyboardType: TextInputType.number,
                ),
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
