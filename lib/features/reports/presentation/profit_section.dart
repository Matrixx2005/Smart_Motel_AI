import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/load_failure.dart';
import '../../billing/application/billing_providers.dart';
import '../../properties/application/property_providers.dart';
import '../../rooms/application/room_providers.dart';
import '../../rooms/domain/room.dart';
import '../application/report_providers.dart';
import '../data/csv_export.dart';
import '../data/xlsx_builder.dart';
import '../domain/profit_report.dart';

String _m(DateTime d) => 'T${d.month}/${d.year}';

/// Lãi lỗ theo tháng: phải thu (hóa đơn đã lập), đã thu, chi phí, lợi nhuận
/// theo tiền thực thu và tỷ lệ lấp đầy; kèm chi phí theo loại.
class ProfitSection extends ConsumerStatefulWidget {
  const ProfitSection({super.key});

  @override
  ConsumerState<ProfitSection> createState() => _ProfitSectionState();
}

class _ProfitSectionState extends ConsumerState<ProfitSection> {
  int _months = 6;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(profitReportProvider(_months));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Lãi lỗ theo tháng',
                style: Theme.of(context).textTheme.titleMedium),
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
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: async.when(
              loading: () => const LinearProgressIndicator(),
              error: (_, __) => LoadFailure(
                  message: 'Chưa tải được số liệu lãi lỗ.',
                  onRetry: () => ref.invalidate(profitReportProvider(_months))),
              data: (report) => report == null
                  ? const Text('Chưa có dữ liệu.')
                  : _ProfitBody(report: report),
            ),
          ),
        ),
      ],
    );
  }
}

class _ProfitBody extends StatelessWidget {
  const _ProfitBody({required this.report});
  final ProfitReport report;

  @override
  Widget build(BuildContext context) {
    TextStyle money(int v) => TextStyle(
        fontWeight: FontWeight.bold,
        color: v < 0 ? context.colors.danger : context.colors.success);
    const bold = TextStyle(fontWeight: FontWeight.w700);
    final totalExpense = report.expense;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            key: const ValueKey('profit-table'),
            columnSpacing: 28,
            columns: const [
              DataColumn(label: Text('Tháng')),
              DataColumn(
                  numeric: true,
                  label: Tooltip(
                      message: 'Tổng hóa đơn đã lập cho kỳ',
                      child: Text('Phải thu'))),
              DataColumn(
                  numeric: true,
                  label: Tooltip(
                      message: 'Tiền thực nhận trong tháng',
                      child: Text('Đã thu'))),
              DataColumn(numeric: true, label: Text('Chi phí')),
              DataColumn(
                  numeric: true,
                  label: Tooltip(
                      message: 'Đã thu − Chi phí', child: Text('Lợi nhuận'))),
              DataColumn(numeric: true, label: Text('Lấp đầy')),
            ],
            rows: [
              for (final m in report.months)
                DataRow(cells: [
                  DataCell(Text(_m(m.month))),
                  DataCell(Text(formatCurrency(m.billed))),
                  DataCell(Text(formatCurrency(m.collected))),
                  DataCell(Text(formatCurrency(m.expense))),
                  DataCell(
                      Text(formatCurrency(m.profit), style: money(m.profit))),
                  DataCell(Text(m.totalRooms == 0
                      ? '—'
                      : '${m.occupancy.toStringAsFixed(0)}% '
                          '(${m.occupiedRooms}/${m.totalRooms})')),
                ]),
              DataRow(
                color: WidgetStatePropertyAll(context.colors.neutralBg),
                cells: [
                  const DataCell(Text('Cộng', style: bold)),
                  DataCell(Text(formatCurrency(report.billed), style: bold)),
                  DataCell(Text(formatCurrency(report.collected), style: bold)),
                  DataCell(Text(formatCurrency(totalExpense), style: bold)),
                  DataCell(Text(formatCurrency(report.profit),
                      style: money(report.profit))),
                  const DataCell(Text('')),
                ],
              ),
            ],
          ),
        ),
        if (report.billed > report.collected) ...[
          const SizedBox(height: 8),
          Text(
              'Còn ${formatCurrency(report.billed - report.collected)} hóa đơn '
              'chưa thu trong khoảng này (gồm cả tiền thu trễ sang tháng sau).',
              style:
                  TextStyle(color: context.colors.textSecondary, fontSize: 12)),
        ],
        const SizedBox(height: 20),
        Text('Chi phí theo loại',
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        if (report.expenseByCategory.isEmpty)
          Text('Chưa ghi chi phí nào trong khoảng này.',
              style: TextStyle(color: context.colors.textSecondary))
        else
          for (final e in report.expenseByCategory)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                SizedBox(width: 150, child: Text(e.key.label)),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: totalExpense == 0 ? 0 : e.value / totalExpense,
                      minHeight: 8,
                      backgroundColor: context.colors.neutralBg,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                    width: 110,
                    child: Text(formatCurrency(e.value),
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontWeight: FontWeight.w600))),
              ]),
            ),
      ],
    );
  }
}

/// Xuất báo cáo ra file Excel: tổng quan, lãi lỗ 12 tháng, chi phí theo loại.
Future<void> exportReportExcel(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    // Giữ provider sống tới khi tải xong (không có màn hình nào đang xem
    // báo cáo 12 tháng thì nó tự hủy giữa chừng).
    final keep = ref.listenManual(profitReportProvider(12), (_, __) {});
    final ProfitReport? report;
    try {
      report = await ref.read(profitReportProvider(12).future);
    } finally {
      keep.close();
    }
    final rooms = ref.read(roomsProvider).valueOrNull ?? const <Room>[];
    final stats = ref.read(dashboardStatsProvider).valueOrNull;
    final property = ref.read(currentPropertyProvider);
    if (report == null || property == null) return;
    final now = DateTime.now();
    int count(RoomStatus s) => rooms.where((r) => r.status == s).length;
    final occupied = count(RoomStatus.occupied);
    final bytes = buildXlsx([
      XlsxSheet('Tổng quan', [
        ['Báo cáo nhà trọ', property.name],
        ['Ngày xuất', '${now.day}/${now.month}/${now.year}'],
        [],
        ['Tổng số phòng', rooms.length],
        ['Phòng đang thuê', occupied],
        ['Phòng trống', count(RoomStatus.available)],
        ['Phòng đang sửa', count(RoomStatus.maintenance)],
        [
          'Tỷ lệ lấp đầy (%)',
          rooms.isEmpty ? 0 : (occupied * 1000 / rooms.length).round() / 10
        ],
        [],
        ['Tổng công nợ hiện tại (đ)', stats?.outstandingDebt ?? 0],
        ['Phải thu 12 tháng (đ)', report.billed],
        ['Đã thu 12 tháng (đ)', report.collected],
        ['Chi phí 12 tháng (đ)', report.expense],
        ['Lợi nhuận 12 tháng (đ)', report.profit],
      ], columnWidths: const [
        30,
        28
      ]),
      XlsxSheet('Lãi lỗ theo tháng', [
        [
          'Tháng',
          'Phải thu (đ)',
          'Đã thu (đ)',
          'Chi phí (đ)',
          'Lợi nhuận (đ)',
          'Phòng có thuê',
          'Tổng phòng',
          'Lấp đầy (%)'
        ],
        for (final m in report.months)
          [
            _m(m.month),
            m.billed,
            m.collected,
            m.expense,
            m.profit,
            m.occupiedRooms,
            m.totalRooms,
            (m.occupancy * 10).round() / 10,
          ],
        [
          'Cộng',
          report.billed,
          report.collected,
          report.expense,
          report.profit,
        ],
      ], columnWidths: const [
        12,
        16,
        16,
        16,
        16,
        14,
        12,
        12
      ]),
      XlsxSheet('Chi phí theo loại', [
        ['Loại chi phí', 'Số tiền (đ)', 'Tỷ lệ (%)'],
        for (final e in report.expenseByCategory)
          [
            e.key.label,
            e.value,
            report.expense == 0
                ? 0
                : (e.value * 1000 / report.expense).round() / 10,
          ],
      ], columnWidths: const [
        26,
        16,
        12
      ]),
    ]);
    final stamp = '${now.year}${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}';
    final ok = downloadBytes('bao_cao_nha_tro_$stamp.xlsx', bytes,
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    messenger.showSnackBar(SnackBar(
        content: Text(ok
            ? 'Đã xuất file Excel.'
            : 'Xuất file chỉ hỗ trợ trên bản web.')));
  } catch (_) {
    messenger.showSnackBar(const SnackBar(
        content: Text('Chưa xuất được báo cáo. Vui lòng thử lại.')));
  }
}
