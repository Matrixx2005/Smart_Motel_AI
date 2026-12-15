import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/user_error.dart';
import '../../../billing/domain/meter_type.dart';
import '../../../contract_templates/data/contract_html_builder.dart';
import '../../../contract_templates/data/contract_print.dart';
import '../../../contract_templates/domain/contract_template.dart';
import '../../../contract_templates/domain/contract_template_renderer.dart';
import '../../../tenants/domain/contract.dart';
import '../../application/tenant_portal_providers.dart';
import '../../domain/portal_alerts.dart';
import '../../domain/tenant_portal_data.dart';
import '../../domain/tenant_portal_extras.dart';
import 'tenant_portal_contract_summary.dart' show fmtDate;

String _fmtNum(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

/// Thông báo tự tính: hóa đơn mới/sắp đến hạn/quá hạn, hợp đồng sắp hết hạn.
class TenantPortalAlerts extends StatelessWidget {
  const TenantPortalAlerts({
    super.key,
    required this.invoices,
    required this.contract,
    required this.showBilling,
    this.renewal,
    this.today,
  });
  final List<TenantPortalInvoice> invoices;
  final TenantPortalContract contract;
  final bool showBilling;
  final PortalRenewal? renewal;
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    final alerts = buildPortalAlerts(
      today: today ?? DateTime.now(),
      invoices: invoices,
      contract: contract,
      renewal: renewal,
      showBilling: showBilling,
    );
    if (alerts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(children: [
        for (final a in alerts)
          Card(
            color: switch (a.level) {
              PortalAlertLevel.danger => context.colors.dangerBg,
              PortalAlertLevel.warning => context.colors.warningBg,
              PortalAlertLevel.info => context.colors.infoBg,
            },
            child: ListTile(
              dense: true,
              leading: Icon(
                  a.level == PortalAlertLevel.info
                      ? AppIcons.notificationsActive
                      : AppIcons.warningAmber,
                  color: switch (a.level) {
                    PortalAlertLevel.danger => context.colors.danger,
                    PortalAlertLevel.warning => context.colors.warning,
                    PortalAlertLevel.info => context.colors.info,
                  }),
              title: Text(a.message),
            ),
          ),
      ]),
    );
  }
}

/// Yêu cầu gia hạn hợp đồng gửi tới chủ trọ.
class TenantPortalRenewalSection extends ConsumerStatefulWidget {
  const TenantPortalRenewalSection({
    super.key,
    required this.contract,
    required this.renewal,
    required this.onChanged,
  });
  final TenantPortalContract contract;
  final PortalRenewal? renewal;
  final VoidCallback onChanged;
  @override
  ConsumerState<TenantPortalRenewalSection> createState() =>
      _RenewalSectionState();
}

class _RenewalSectionState extends ConsumerState<TenantPortalRenewalSection> {
  bool _busy = false;

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _request() async {
    final months = ValueNotifier<int>(6);
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Xin gia hạn hợp đồng'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          ValueListenableBuilder<int>(
            valueListenable: months,
            builder: (_, v, __) => DropdownButtonFormField<int>(
              initialValue: v,
              decoration:
                  const InputDecoration(labelText: 'Gia hạn thêm (tháng)'),
              items: const [1, 3, 6, 12, 24]
                  .map((m) =>
                      DropdownMenuItem(value: m, child: Text('$m tháng')))
                  .toList(),
              onChanged: (m) => months.value = m ?? 6,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: note,
            maxLength: 500,
            maxLines: 3,
            decoration: const InputDecoration(
                labelText: 'Lời nhắn cho chủ trọ (không bắt buộc)',
                border: OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Hủy')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Gửi yêu cầu')),
        ],
      ),
    );
    final text = note.text.trim();
    final chosen = months.value;
    note.dispose();
    months.dispose();
    if (ok != true || _busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(tenantPortalRepositoryProvider).requestRenewal(
          contractId: widget.contract.id,
          months: chosen,
          note: text.isEmpty ? null : text);
      _toast('Đã gửi yêu cầu gia hạn tới chủ trọ.');
      widget.onChanged();
    } catch (e) {
      _toast(userErrorMessage(e,
          fallback: 'Chưa gửi được yêu cầu gia hạn. Hãy thử lại.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel(String id) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(tenantPortalRepositoryProvider).cancelRenewal(id);
      _toast('Đã hủy yêu cầu gia hạn.');
      widget.onChanged();
    } catch (e) {
      _toast(userErrorMessage(e, fallback: 'Chưa hủy được. Hãy thử lại.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.contract;
    if (c.status != ContractStatus.active || c.endDate == null) {
      return const SizedBox.shrink();
    }
    final r = widget.renewal;
    final status = r == null
        ? null
        : switch (r.status) {
            'pending' => 'Đang chờ chủ trọ xử lý',
            'approved' => 'Chủ trọ đã đồng ý',
            'declined' => 'Chủ trọ chưa đồng ý',
            _ => 'Đã hủy',
          };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Gia hạn hợp đồng',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('Hợp đồng hết hạn ngày ${fmtDate(c.endDate)}.'),
          if (r != null && r.status != 'cancelled') ...[
            const SizedBox(height: 8),
            Text('Yêu cầu gần nhất: gia hạn ${r.months} tháng — $status.',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            if (r.response != null) Text('Phản hồi: ${r.response}'),
          ],
          const SizedBox(height: 8),
          if (r?.isPending == true)
            OutlinedButton(
                onPressed: _busy ? null : () => _cancel(r!.id),
                child: const Text('Hủy yêu cầu'))
          else
            FilledButton.icon(
                onPressed: _busy ? null : _request,
                icon: const Icon(AppIcons.eventRepeat),
                label: const Text('Xin gia hạn')),
        ]),
      ),
    );
  }
}

/// Biểu đồ cột lượng điện/nước tiêu thụ các kỳ gần nhất.
class TenantPortalConsumptionChart extends StatelessWidget {
  const TenantPortalConsumptionChart({super.key, required this.readings});
  final List<TenantPortalMeterReading> readings;

  @override
  Widget build(BuildContext context) {
    final charts = <Widget>[];
    for (final type in MeterType.values) {
      final rows = readings
          .where((r) => r.meterType == type && r.consumption != null)
          .toList()
        ..sort((a, b) => a.periodMonth.compareTo(b.periodMonth));
      if (rows.length < 2) continue;
      final maxV =
          rows.map((r) => r.consumption!).reduce((a, b) => a > b ? a : b);
      final color = type == MeterType.electricity
          ? context.colors.warning
          : context.colors.info;
      charts.add(Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${type.label} tiêu thụ (${type.unit})',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          SizedBox(
            height: 130,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final r in rows)
                Expanded(
                  child: Semantics(
                    label:
                        '${type.label} tháng ${r.periodMonth.month}/${r.periodMonth.year}: ${_fmtNum(r.consumption!)} ${type.unit}',
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(_fmtNum(r.consumption!),
                              style: const TextStyle(fontSize: 11)),
                          const SizedBox(height: 2),
                          Container(
                              height: maxV <= 0
                                  ? 2
                                  : (r.consumption! / maxV * 80)
                                      .clamp(2, 80)
                                      .toDouble(),
                              margin: const EdgeInsets.symmetric(horizontal: 6),
                              decoration: BoxDecoration(
                                  color: color,
                                  borderRadius: BorderRadius.circular(3))),
                          const SizedBox(height: 4),
                          Text(
                              '${r.periodMonth.month}/${r.periodMonth.year % 100}',
                              style: const TextStyle(fontSize: 11)),
                        ]),
                  ),
                ),
            ]),
          ),
        ]),
      ));
    }
    if (charts.isEmpty) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Biểu đồ điện nước',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          ...charts,
        ]),
      ),
    );
  }
}

/// Thông tin phòng: người đang ở, tài sản trong phòng và biên bản bàn giao.
class TenantPortalRoomInfoSection extends StatelessWidget {
  const TenantPortalRoomInfoSection({
    super.key,
    required this.extras,
    required this.showBilling,
  });
  final TenantPortalExtras extras;
  final bool showBilling;

  @override
  Widget build(BuildContext context) {
    if (extras.occupants.isEmpty &&
        extras.assets.isEmpty &&
        extras.handover.isEmpty) {
      return const SizedBox.shrink();
    }
    final title = Theme.of(context).textTheme.titleMedium;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Thông tin phòng', style: title),
          if (extras.occupants.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
                'Đang ở (${extras.occupants.length} người): ${extras.occupants.map((o) => o.isRepresentative ? '${o.fullName} (đại diện)' : o.fullName).join(', ')}'),
          ],
          if (extras.assets.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('Tài sản trong phòng',
                style: TextStyle(fontWeight: FontWeight.w600)),
            for (final a in extras.assets)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                    '• ${a.name} ×${a.quantity} — ${assetConditionLabel(a.condition)}${a.notes == null || a.notes!.isEmpty ? '' : ' (${a.notes})'}',
                    style: TextStyle(
                        color:
                            a.condition == 'damaged' || a.condition == 'missing'
                                ? context.colors.danger
                                : null)),
              ),
          ],
          if (extras.handover.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('Biên bản bàn giao',
                style: TextStyle(fontWeight: FontWeight.w600)),
            for (final h in extras.handover)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('${h.typeLabel} · ${fmtDate(h.date)}'),
                subtitle: showBilling && h.compensationAmount != null
                    ? Text('Đền bù: ${formatCurrency(h.compensationAmount!)}')
                    : null,
                children: [
                  if (h.notes != null && h.notes!.isNotEmpty)
                    Align(
                        alignment: Alignment.centerLeft,
                        child: Text('Ghi chú: ${h.notes}')),
                  for (final i in h.items)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                          '• ${i.assetName}: ${assetConditionLabel(i.condition)}${i.note == null || i.note!.isEmpty ? '' : ' (${i.note})'}'),
                    ),
                ],
              ),
          ],
        ]),
      ),
    );
  }
}

/// In hoặc lưu PDF hợp đồng (dùng mẫu của chủ trọ nếu có, kèm chữ ký đã có).
class TenantPortalContractActions extends StatelessWidget {
  const TenantPortalContractActions({
    super.key,
    required this.contract,
    required this.property,
    required this.tenants,
    required this.extras,
  });
  final TenantPortalContract contract;
  final TenantPortalPropertyInfo property;
  final List<TenantPortalTenant> tenants;
  final TenantPortalExtras extras;

  void _print(BuildContext context) {
    final template = (extras.contractTemplate?.trim().isNotEmpty ?? false)
        ? extras.contractTemplate!
        : defaultContractTemplateContent;
    final names = (extras.occupants.isNotEmpty
            ? extras.occupants.map((o) => o.fullName)
            : tenants.map((t) => t.fullName))
        .join(', ');
    final rendered = ContractTemplateRenderer.renderValues(
      template: template,
      tenantName: names,
      roomCode: contract.roomCode,
      monthlyRent: contract.monthlyRent,
      depositAmount: contract.depositAmount,
      startDate: contract.startDate,
      endDate: contract.endDate,
      propertyName: property.name,
      propertyAddress: property.address,
    );
    final html = buildContractHtml(
      renderedContent: rendered,
      roomCode: contract.roomCode,
      tenantSignatureBase64: extras.tenantSignature,
      landlordSignatureBase64: extras.landlordSignature,
    );
    if (!printContractHtml(html)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Không thể mở tab in hợp đồng — trình duyệt có thể đang chặn pop-up.')));
    }
  }

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerRight,
        child: OutlinedButton.icon(
          onPressed: () => _print(context),
          icon: const Icon(AppIcons.print),
          label: const Text('In / Lưu PDF hợp đồng'),
        ),
      );
}
