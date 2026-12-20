import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/user_error.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../reports/data/csv_builder.dart';
import '../../reports/data/csv_export.dart';
import '../application/billing_providers.dart';
import '../domain/meter_sheet.dart';
import '../domain/meter_type.dart';

String _short(DateTime d) => 'T${d.month}';
String _long(DateTime d) => 'Tháng ${d.month}/${d.year}';

/// Thống kê điện nước theo tháng: tổng cả trọ (biểu đồ), từng phòng theo tháng
/// (bảng) và chi tiết số đầu/số cuối của tháng đang chọn.
class MeterStatsTab extends ConsumerStatefulWidget {
  const MeterStatsTab({super.key, required this.period, this.showWater = true});

  final DateTime period;

  /// Nhà trọ tính nước theo chỉ số (m³); nếu không, chỉ thống kê điện.
  final bool showWater;

  @override
  ConsumerState<MeterStatsTab> createState() => _MeterStatsTabState();
}

class _MeterStatsTabState extends ConsumerState<MeterStatsTab> {
  MeterType _type = MeterType.electricity;
  int _months = 6;

  ({DateTime from, DateTime to}) get _range => (
        from: DateTime(widget.period.year, widget.period.month - _months + 1),
        to: DateTime(widget.period.year, widget.period.month),
      );

  void _export(List<MeterUsage> usage) {
    final rows = <List<Object?>>[
      [
        'Tháng',
        'Phòng',
        'Loại',
        'Số đầu',
        'Số cuối',
        'Tiêu thụ',
        'Đơn giá',
        'Thành tiền'
      ],
      for (final u in usage)
        [
          '${u.period.month}/${u.period.year}',
          u.roomCode,
          u.type.label,
          u.startValue,
          u.endValue,
          u.consumption,
          u.unitPrice,
          u.amount,
        ],
    ];
    final ok = downloadCsv(
        'dien_nuoc_${_range.from.year}${_range.from.month.toString().padLeft(2, '0')}'
        '_${_range.to.year}${_range.to.month.toString().padLeft(2, '0')}.csv',
        buildCsv(rows));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok
            ? 'Đã xuất file CSV điện nước.'
            : 'Xuất file chỉ hỗ trợ trên bản web.')));
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.showWater ? _type : MeterType.electricity;
    final range = _range;
    final controls = Wrap(
      spacing: 12,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SegmentedButton<MeterType>(
          segments: [
            const ButtonSegment(
                value: MeterType.electricity,
                icon: Icon(AppIcons.bolt, size: 18),
                label: Text('Điện')),
            if (widget.showWater)
              const ButtonSegment(
                  value: MeterType.water,
                  icon: Icon(AppIcons.waterDrop, size: 18),
                  label: Text('Nước')),
          ],
          showSelectedIcon: false,
          selected: {type},
          onSelectionChanged: (s) => setState(() => _type = s.first),
        ),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 6, label: Text('6 tháng')),
            ButtonSegment(value: 12, label: Text('12 tháng')),
          ],
          showSelectedIcon: false,
          selected: {_months},
          onSelectionChanged: (s) => setState(() => _months = s.first),
        ),
      ],
    );
    return ref.watch(meterUsageProvider(range)).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => EmptyState(
              icon: AppIcons.cloudOff,
              title: 'Chưa tải được thống kê',
              message: userErrorMessage(e),
              actionLabel: 'Tải lại',
              onAction: () => ref.invalidate(meterUsageProvider(range))),
          data: (all) {
            final usage = all.where((u) => u.type == type).toList();
            final totals = monthlyTotals(all, type, range.from, range.to);
            final current = totals.last;
            final previous =
                totals.length > 1 ? totals[totals.length - 2] : null;
            final alerts = usageAlerts(all, type, widget.period);
            final rangeTotal =
                totals.fold<double>(0, (s, t) => s + t.consumption);
            final rangeAmount = totals.fold<int>(0, (s, t) => s + t.amount);
            final change = previous == null || previous.consumption == 0
                ? null
                : (current.consumption - previous.consumption) /
                    previous.consumption;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(children: [
                  Expanded(child: controls),
                  IconButton(
                    tooltip: 'Xuất CSV',
                    onPressed: all.isEmpty ? null : () => _export(all),
                    icon: const Icon(AppIcons.download),
                  ),
                ]),
                const SizedBox(height: 16),
                Wrap(spacing: 12, runSpacing: 12, children: [
                  _Kpi(
                      label: _long(widget.period),
                      value: '${formatMeter(current.consumption)} ${type.unit}',
                      note: change == null
                          ? '${current.rooms} phòng có số liệu'
                          : '${change >= 0 ? '▲' : '▼'} '
                              '${(change.abs() * 100).toStringAsFixed(0)}% so với ${_short(previous!.period)}'),
                  _Kpi(
                      label:
                          'Tiền ${type.label.toLowerCase()} ${_short(widget.period)}',
                      value: formatCurrency(current.amount),
                      note: current.rooms == 0
                          ? 'Chưa có số liệu'
                          : 'TB ${formatCurrency((current.amount / current.rooms).round())}/phòng'),
                  _Kpi(
                      label: '$_months tháng gần nhất',
                      value: '${formatMeter(rangeTotal)} ${type.unit}',
                      note: formatCurrency(rangeAmount)),
                ]),
                if (alerts.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _Panel(
                    title: 'Cần kiểm tra ${_short(widget.period)}',
                    subtitle: 'Phòng dùng ${type.label.toLowerCase()} khác hẳn '
                        '3 tháng trước: có thể rò rỉ, đồng hồ hỏng hoặc ghi nhầm số.',
                    child: Column(children: [
                      for (final a in alerts)
                        ListTile(
                          key: ValueKey('usage-alert-${a.roomId}'),
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(AppIcons.warningAmber,
                              color: context.colors.warning),
                          title: Text(
                              'Phòng ${a.roomCode}: ${formatMeter(a.consumption)} ${type.unit}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(a.message),
                        ),
                    ]),
                  ),
                ],
                const SizedBox(height: 16),
                _Panel(
                  title: 'Cả trọ theo tháng',
                  subtitle:
                      'Tổng ${type.label.toLowerCase()} tiêu thụ (${type.unit}) — rê chuột hoặc chạm vào cột để xem chi tiết.',
                  child: _MonthlyBars(totals: totals, unit: type.unit),
                ),
                const SizedBox(height: 16),
                _Panel(
                  title: 'Từng phòng theo tháng',
                  subtitle:
                      'Lượng tiêu thụ (${type.unit}); — là chưa ghi chỉ số.',
                  child: usage.isEmpty
                      ? const _Empty()
                      : _RoomMonthTable(
                          usage: usage,
                          totals: totals,
                          selected: widget.period),
                ),
                const SizedBox(height: 16),
                _Panel(
                  title: 'Chốt ${_long(widget.period).toLowerCase()}',
                  subtitle: 'Số đầu, số cuối và thành tiền của từng phòng.',
                  child: _MonthDetail(
                      usage: usage
                          .where((u) =>
                              u.period.year == widget.period.year &&
                              u.period.month == widget.period.month)
                          .toList(),
                      unit: type.unit),
                ),
              ],
            );
          },
        );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text('Chưa có chỉ số nào trong khoảng này.',
            style: TextStyle(color: context.colors.textSecondary)),
      );
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.label, required this.value, required this.note});
  final String label, value, note;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 230,
        child: Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: TextStyle(
                        color: context.colors.textSecondary, fontSize: 12)),
                const SizedBox(height: 4),
                Text(value,
                    style: const TextStyle(
                        fontSize: 22, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(note,
                    style: TextStyle(
                        color: context.colors.textSecondary, fontSize: 12)),
              ],
            ),
          ),
        ),
      );
}

class _Panel extends StatelessWidget {
  const _Panel(
      {required this.title, required this.subtitle, required this.child});
  final String title, subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(subtitle,
                  style: TextStyle(
                      color: context.colors.textSecondary, fontSize: 12)),
              const SizedBox(height: 14),
              child,
            ],
          ),
        ),
      );
}

/// Cột theo tháng, một chuỗi nên một màu; tháng đang chọn đậm hơn và mang
/// nhãn số, các tháng khác xem qua tooltip.
class _MonthlyBars extends StatelessWidget {
  const _MonthlyBars({required this.totals, required this.unit});
  final List<MonthlyMeterTotal> totals;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final peak = totals.fold<double>(0, (m, t) => math.max(m, t.consumption));
    return SizedBox(
      height: 200,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < totals.length; i++)
            Expanded(
              child: Tooltip(
                message: '${_long(totals[i].period)}\n'
                    '${formatMeter(totals[i].consumption)} $unit · '
                    '${formatCurrency(totals[i].amount)}\n'
                    '${totals[i].rooms} phòng có số liệu',
                triggerMode: TooltipTriggerMode.tap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (i == totals.length - 1)
                        Text(formatMeter(totals[i].consumption),
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: context.colors.textPrimary)),
                      const SizedBox(height: 4),
                      Container(
                        height: peak == 0
                            ? 2
                            : math.max(2, 140 * totals[i].consumption / peak),
                        constraints: const BoxConstraints(maxWidth: 40),
                        decoration: BoxDecoration(
                          color: i == totals.length - 1
                              ? context.colors.primary
                              : context.colors.primary.withValues(alpha: .38),
                          borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(4)),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(_short(totals[i].period),
                          style: TextStyle(
                              fontSize: 11,
                              color: context.colors.textSecondary)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RoomMonthTable extends StatelessWidget {
  const _RoomMonthTable(
      {required this.usage, required this.totals, required this.selected});
  final List<MeterUsage> usage;
  final List<MonthlyMeterTotal> totals;
  final DateTime selected;

  @override
  Widget build(BuildContext context) {
    final rooms = {for (final u in usage) u.roomId: u.roomCode}.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    double? value(String room, DateTime m) => usage
        .where((u) =>
            u.roomId == room &&
            u.period.year == m.year &&
            u.period.month == m.month)
        .firstOrNull
        ?.consumption;
    const bold = TextStyle(fontWeight: FontWeight.w700);
    bool isSelected(DateTime m) =>
        m.year == selected.year && m.month == selected.month;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 40,
        dataRowMinHeight: 38,
        dataRowMaxHeight: 42,
        columnSpacing: 22,
        columns: [
          const DataColumn(label: Text('Phòng')),
          for (final t in totals)
            DataColumn(
                numeric: true,
                label: Text(_short(t.period),
                    style: isSelected(t.period) ? bold : null)),
          const DataColumn(numeric: true, label: Text('Tổng')),
        ],
        rows: [
          for (final room in rooms)
            DataRow(cells: [
              DataCell(Text(room.value, style: bold)),
              for (final t in totals)
                DataCell(Text(formatMeter(value(room.key, t.period)),
                    style: isSelected(t.period) ? bold : null)),
              DataCell(Text(
                  formatMeter(totals.fold<double>(
                      0, (s, t) => s + (value(room.key, t.period) ?? 0))),
                  style: bold)),
            ]),
          DataRow(
            color: WidgetStatePropertyAll(context.colors.neutralBg),
            cells: [
              const DataCell(Text('Cả trọ', style: bold)),
              for (final t in totals)
                DataCell(Text(formatMeter(t.consumption), style: bold)),
              DataCell(Text(
                  formatMeter(
                      totals.fold<double>(0, (s, t) => s + t.consumption)),
                  style: bold)),
            ],
          ),
        ],
      ),
    );
  }
}

class _MonthDetail extends StatelessWidget {
  const _MonthDetail({required this.usage, required this.unit});
  final List<MeterUsage> usage;
  final String unit;

  @override
  Widget build(BuildContext context) {
    if (usage.isEmpty) {
      return Text('Tháng này chưa ghi chỉ số phòng nào.',
          style: TextStyle(color: context.colors.textSecondary));
    }
    final rows = [...usage]..sort((a, b) => a.roomCode.compareTo(b.roomCode));
    final consumption =
        rows.fold<double>(0, (s, u) => s + (u.consumption ?? 0));
    final amount = rows.fold<int>(0, (s, u) => s + (u.amount ?? 0));
    const bold = TextStyle(fontWeight: FontWeight.w700);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 40,
        dataRowMinHeight: 38,
        dataRowMaxHeight: 42,
        columnSpacing: 26,
        columns: [
          const DataColumn(label: Text('Phòng')),
          const DataColumn(numeric: true, label: Text('Số đầu')),
          const DataColumn(numeric: true, label: Text('Số cuối')),
          DataColumn(numeric: true, label: Text('Tiêu thụ ($unit)')),
          const DataColumn(numeric: true, label: Text('Đơn giá')),
          const DataColumn(numeric: true, label: Text('Thành tiền')),
        ],
        rows: [
          for (final u in rows)
            DataRow(cells: [
              DataCell(Text(u.roomCode, style: bold)),
              DataCell(Text(formatMeter(u.startValue))),
              DataCell(Text(formatMeter(u.endValue))),
              DataCell(Text(u.consumption == null
                  ? 'Thiếu số đầu'
                  : formatMeter(u.consumption))),
              DataCell(Text(
                  u.unitPrice == null ? '—' : formatCurrency(u.unitPrice!))),
              DataCell(Text(u.amount == null ? '—' : formatCurrency(u.amount!),
                  style: bold)),
            ]),
          DataRow(
            color: WidgetStatePropertyAll(context.colors.neutralBg),
            cells: [
              const DataCell(Text('Cả trọ', style: bold)),
              const DataCell(Text('')),
              const DataCell(Text('')),
              DataCell(Text(formatMeter(consumption), style: bold)),
              const DataCell(Text('')),
              DataCell(Text(formatCurrency(amount), style: bold)),
            ],
          ),
        ],
      ),
    );
  }
}
