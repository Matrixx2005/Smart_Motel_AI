import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../shared/widgets/load_failure.dart';
import '../../../shared/widgets/workspace_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/stat_card.dart';
import '../../billing/application/billing_providers.dart';
import '../../billing/data/billing_repository.dart';
import '../../expenses/application/expense_providers.dart';
import '../../expenses/domain/expense.dart';
import '../../properties/application/multi_property_providers.dart';
import '../../properties/application/property_providers.dart';
import '../../properties/domain/property_summary.dart';
import '../../rooms/application/room_providers.dart';
import '../../rooms/domain/room.dart';
import '../data/csv_builder.dart';
import '../data/csv_export.dart';

const _monthNames = [
  '',
  'Tháng 1',
  'Tháng 2',
  'Tháng 3',
  'Tháng 4',
  'Tháng 5',
  'Tháng 6',
  'Tháng 7',
  'Tháng 8',
  'Tháng 9',
  'Tháng 10',
  'Tháng 11',
  'Tháng 12',
];

/// Trang "Báo cáo": tổng số phòng/phòng trống/đang thuê + tỷ lệ lấp
/// đầy, biểu đồ doanh thu 6 tháng gần nhất, bảng Chi phí & Lợi nhuận
/// theo tháng (Lợi nhuận = Doanh thu - Chi phí, xem `features/expenses`),
/// tổng công nợ hiện tại, và nút xuất CSV (mở được bằng Excel) tổng
/// hợp toàn bộ các phần trên.
///
/// Xuất PDF chưa làm ở bản này — cần thêm package `pdf`/`printing`
/// (phải chạy `flutter pub get`, hiện chưa có công cụ chạy lệnh đó
/// thay cho bạn); CSV xuất ra mở trực tiếp bằng Excel là giải pháp
/// tạm trong lúc chưa thêm package.
class ReportsPage extends ConsumerWidget {
  const ReportsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final property = ref.watch(currentPropertyProvider);
    final canExport = ref.watch(roomsProvider).hasValue &&
        ref.watch(dashboardStatsProvider).hasValue &&
        ref.watch(revenueSeriesProvider).hasValue &&
        ref.watch(expenseSeriesProvider).hasValue;

    return Scaffold(
      appBar: WorkspaceAppBar(
        title: const Text('Báo cáo'),
        actions: [
          if (property != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                onPressed: canExport ? () => _exportCsv(context, ref) : null,
                icon: const Icon(AppIcons.download),
                label: const Text('Xuất CSV'),
              ),
            ),
        ],
      ),
      body: property == null
          ? const Center(child: Text('Bạn chưa có nhà trọ nào.'))
          : const _ReportsBody(),
    );
  }

  Future<void> _exportCsv(BuildContext context, WidgetRef ref) async {
    final rooms = ref.read(roomsProvider).valueOrNull ?? const <Room>[];
    final stats = ref.read(dashboardStatsProvider).valueOrNull;
    final revenue =
        ref.read(revenueSeriesProvider).valueOrNull ?? const <MonthlyRevenue>[];
    final expenses =
        ref.read(expenseSeriesProvider).valueOrNull ?? const <MonthlyExpense>[];
    // Phần tử cuối của [expenseSeriesProvider] luôn là tháng hiện tại
    // (xem `ExpenseRepository.fetchExpenseSeries`), nên dùng lại thay
    // vì phải watch thêm `monthlyExpenseTotalProvider` chỉ cho CSV.
    final monthlyExpense = expenses.isEmpty ? 0 : expenses.last.amount;

    final occupied = rooms.where((r) => r.status == RoomStatus.occupied).length;
    final available =
        rooms.where((r) => r.status == RoomStatus.available).length;
    final maintenance =
        rooms.where((r) => r.status == RoomStatus.maintenance).length;

    final rows = <List<Object?>>[
      ['BÁO CÁO NHÀ TRỌ', DateTime.now().toString().split(' ').first],
      [],
      ['Tổng số phòng', rooms.length],
      ['Phòng trống', available],
      ['Phòng đang thuê', occupied],
      ['Phòng đang sửa', maintenance],
      [
        'Tỷ lệ lấp đầy (%)',
        rooms.isEmpty ? 0 : (occupied / rooms.length * 100).toStringAsFixed(1),
      ],
      [],
      ['Doanh thu tháng này', stats?.revenueThisMonth ?? 0],
      ['Chi phí tháng này', monthlyExpense],
      ['Lợi nhuận tháng này', (stats?.revenueThisMonth ?? 0) - monthlyExpense],
      ['Tổng công nợ hiện tại', stats?.outstandingDebt ?? 0],
      [],
      [
        'Doanh thu - Chi phí - Lợi nhuận theo tháng (${revenue.length} tháng gần nhất)'
      ],
      ['Tháng', 'Doanh thu', 'Chi phí', 'Lợi nhuận'],
      for (var i = 0; i < revenue.length; i++)
        [
          '${revenue[i].month.month}/${revenue[i].month.year}',
          revenue[i].amount,
          i < expenses.length ? expenses[i].amount : 0,
          revenue[i].amount - (i < expenses.length ? expenses[i].amount : 0),
        ],
    ];

    final ok = downloadCsv(
      'bao_cao_nha_tro_${DateTime.now().millisecondsSinceEpoch}.csv',
      buildCsv(rows),
    );

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            ok ? 'Đã xuất file CSV.' : 'Xuất file chỉ hỗ trợ trên bản web.'),
      ));
    }
  }
}

class _ReportsBody extends ConsumerWidget {
  const _ReportsBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roomsAsync = ref.watch(roomsProvider);
    final statsAsync = ref.watch(dashboardStatsProvider);
    final revenueAsync = ref.watch(revenueSeriesProvider);
    final expenseAsync = ref.watch(expenseSeriesProvider);
    final propertyCount =
        ref.watch(myPropertiesProvider).valueOrNull?.length ?? 1;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Phòng', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          roomsAsync.when(
            loading: () => const LinearProgressIndicator(),
            error: (error, _) => LoadFailure(
                message: 'Chưa tải được thống kê phòng.',
                onRetry: () => ref.invalidate(roomsProvider)),
            data: (rooms) => _RoomStatsRow(rooms: rooms),
          ),
          const SizedBox(height: 32),
          Text('Doanh thu 6 tháng gần nhất',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: revenueAsync.when(
                loading: () => const SizedBox(
                  height: 180,
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (error, _) => LoadFailure(
                    message: 'Chưa tải được doanh thu.',
                    onRetry: () => ref.invalidate(revenueSeriesProvider)),
                data: (series) => _RevenueBarChart(series: series),
              ),
            ),
          ),
          const SizedBox(height: 32),
          Text('Chi phí & Lợi nhuận theo tháng',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: revenueAsync.when(
                loading: () => const LinearProgressIndicator(),
                error: (error, _) => LoadFailure(
                    message: 'Chưa tải được doanh thu.',
                    onRetry: () => ref.invalidate(revenueSeriesProvider)),
                data: (revenueSeries) => expenseAsync.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (error, _) => LoadFailure(
                      message: 'Chưa tải được chi phí.',
                      onRetry: () => ref.invalidate(expenseSeriesProvider)),
                  data: (expenseSeries) => _ProfitTable(
                    revenue: revenueSeries,
                    expense: expenseSeries,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 32),
          Text('Công nợ', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: statsAsync.when(
                loading: () => const LinearProgressIndicator(),
                error: (error, _) => LoadFailure(
                    message: 'Chưa tải được công nợ.',
                    onRetry: () => ref.invalidate(dashboardStatsProvider)),
                data: (stats) => Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: MediaQuery.sizeOf(context).width < 600
                          ? double.infinity
                          : 360,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Doanh thu tháng này: ${formatCurrency(stats?.revenueThisMonth ?? 0)}',
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Tổng công nợ hiện tại: ${formatCurrency(stats?.outstandingDebt ?? 0)}',
                            style: TextStyle(
                              color: (stats?.outstandingDebt ?? 0) > 0
                                  ? context.colors.danger
                                  : null,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () => context.go('/billing'),
                      child: const Text('Xem chi tiết công nợ'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Chỉ hiện khi quản lý từ 2 nhà trọ trở lên — so sánh hiệu
          // quả giữa các nhà trọ (xem "Vận hành nhiều nhà trọ").
          if (propertyCount > 1) ...[
            const SizedBox(height: 32),
            Text('So sánh giữa các nhà trọ',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Consumer(
              builder: (context, ref, _) {
                final summariesAsync = ref.watch(allPropertySummariesProvider);
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: summariesAsync.when(
                      loading: () => const LinearProgressIndicator(),
                      error: (error, _) => LoadFailure(
                          message: 'Chưa tải được số liệu các nhà trọ.',
                          onRetry: () =>
                              ref.invalidate(allPropertySummariesProvider)),
                      data: (summaries) =>
                          _PropertyComparisonTable(summaries: summaries),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// Bảng so sánh doanh thu/chi phí/lợi nhuận/lấp đầy/công nợ THÁNG NÀY
/// giữa TẤT CẢ nhà trọ người dùng quản lý — dùng chung
/// [PropertySummary] với "Tổng hợp nhiều nhà trọ" ở `PropertiesPage`,
/// chỉ khác chỗ hiển thị (ở đây đặt cạnh các báo cáo khác của trang
/// Báo cáo thay vì trang Nhà trọ).
class _PropertyComparisonTable extends StatelessWidget {
  const _PropertyComparisonTable({required this.summaries});

  final List<PropertySummary> summaries;

  @override
  Widget build(BuildContext context) {
    if (summaries.isEmpty) return const Text('Chưa có dữ liệu.');

    final best = summaries
        .reduce((a, b) => a.profitThisMonth >= b.profitThisMonth ? a : b);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columns: const [
          DataColumn(label: Text('Nhà trọ')),
          DataColumn(label: Text('Doanh thu'), numeric: true),
          DataColumn(label: Text('Chi phí'), numeric: true),
          DataColumn(label: Text('Lợi nhuận'), numeric: true),
          DataColumn(label: Text('Tỷ lệ lấp đầy'), numeric: true),
          DataColumn(label: Text('Công nợ'), numeric: true),
        ],
        rows: [
          for (final s in summaries)
            DataRow(cells: [
              DataCell(Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(s.propertyName),
                  if (s.propertyId == best.propertyId &&
                      summaries.length > 1) ...[
                    const SizedBox(width: 6),
                    Icon(AppIcons.emojiEvents,
                        size: 16, color: context.colors.warning),
                  ],
                ],
              )),
              DataCell(Text(formatCurrency(s.revenueThisMonth))),
              DataCell(Text(formatCurrency(s.expenseThisMonth))),
              DataCell(
                Text(
                  formatCurrency(s.profitThisMonth),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: s.profitThisMonth < 0
                        ? context.colors.danger
                        : context.colors.success,
                  ),
                ),
              ),
              DataCell(Text('${s.occupancyRate.toStringAsFixed(0)}%'
                  ' (${s.occupiedRooms}/${s.totalRooms})')),
              DataCell(
                Text(
                  formatCurrency(s.outstandingDebt),
                  style: TextStyle(
                      color:
                          s.outstandingDebt > 0 ? context.colors.danger : null),
                ),
              ),
            ]),
        ],
      ),
    );
  }
}

class _RoomStatsRow extends StatelessWidget {
  const _RoomStatsRow({required this.rooms});

  final List<Room> rooms;

  @override
  Widget build(BuildContext context) {
    final occupied = rooms.where((r) => r.status == RoomStatus.occupied).length;
    final available =
        rooms.where((r) => r.status == RoomStatus.available).length;
    final occupancyRate = rooms.isEmpty ? 0.0 : occupied / rooms.length * 100;

    return LayoutBuilder(
        builder: (context, box) => Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                SizedBox(
                  width: box.maxWidth < 700
                      ? (box.maxWidth - 16) / 2
                      : (box.maxWidth - 48) / 4,
                  child: StatCard(
                    title: 'Tổng số phòng',
                    value: '${rooms.length}',
                    icon: AppIcons.meetingRoom,
                    color: context.colors.primary,
                  ),
                ),
                SizedBox(
                  width: box.maxWidth < 700
                      ? (box.maxWidth - 16) / 2
                      : (box.maxWidth - 48) / 4,
                  child: StatCard(
                    title: 'Phòng trống',
                    value: '$available',
                    icon: AppIcons.doorFrontDoor,
                    color: context.colors.info,
                  ),
                ),
                SizedBox(
                  width: box.maxWidth < 700
                      ? (box.maxWidth - 16) / 2
                      : (box.maxWidth - 48) / 4,
                  child: StatCard(
                    title: 'Đang thuê',
                    value: '$occupied',
                    icon: AppIcons.kingBed,
                    color: context.colors.success,
                  ),
                ),
                SizedBox(
                  width: box.maxWidth < 700
                      ? (box.maxWidth - 16) / 2
                      : (box.maxWidth - 48) / 4,
                  child: StatCard(
                    title: 'Tỷ lệ lấp đầy',
                    value: '${occupancyRate.toStringAsFixed(0)}%',
                    icon: AppIcons.pieChart,
                    color: context.colors.warning,
                  ),
                ),
              ],
            ));
  }
}

/// Bảng Doanh thu - Chi phí - Lợi nhuận theo tháng. [revenue] và
/// [expense] PHẢI cùng độ dài và cùng thứ tự tháng (cả hai đều sinh
/// từ `List.generate(months, ...)` ở repository tương ứng — xem
/// `BillingRepository.fetchRevenueSeries` /
/// `ExpenseRepository.fetchExpenseSeries`), nên ghép thẳng theo index
/// mà không cần dò theo tháng.
class _ProfitTable extends StatelessWidget {
  const _ProfitTable({required this.revenue, required this.expense});

  final List<MonthlyRevenue> revenue;
  final List<MonthlyExpense> expense;

  @override
  Widget build(BuildContext context) {
    if (revenue.isEmpty) {
      return const Text('Chưa có dữ liệu.');
    }

    final totalRevenue = revenue.fold<int>(0, (sum, p) => sum + p.amount);
    final totalExpense = expense.fold<int>(0, (sum, p) => sum + p.amount);
    final totalProfit = totalRevenue - totalExpense;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columns: const [
              DataColumn(label: Text('Tháng')),
              DataColumn(label: Text('Doanh thu'), numeric: true),
              DataColumn(label: Text('Chi phí'), numeric: true),
              DataColumn(label: Text('Lợi nhuận'), numeric: true),
            ],
            rows: List.generate(revenue.length, (i) {
              final r = revenue[i].amount;
              final e = i < expense.length ? expense[i].amount : 0;
              final profit = r - e;
              return DataRow(cells: [
                DataCell(Text(
                    '${_monthNames[revenue[i].month.month]} ${revenue[i].month.year}')),
                DataCell(Text(formatCurrency(r))),
                DataCell(Text(formatCurrency(e))),
                DataCell(
                  Text(
                    formatCurrency(profit),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: profit < 0
                          ? context.colors.danger
                          : context.colors.success,
                    ),
                  ),
                ),
              ]);
            }),
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 24,
          runSpacing: 8,
          children: [
            Text(
              'Tổng doanh thu: ${formatCurrency(totalRevenue)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text(
              'Tổng chi phí: ${formatCurrency(totalExpense)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text(
              'Tổng lợi nhuận: ${formatCurrency(totalProfit)}',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: totalProfit < 0
                    ? context.colors.danger
                    : context.colors.success,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Biểu đồ cột tự vẽ (không dùng package biểu đồ) — đủ cho 6 cột,
/// tránh thêm dependency mới khi hiện chưa có cách chạy
/// `flutter pub get` thay người dùng.
class _RevenueBarChart extends StatelessWidget {
  const _RevenueBarChart({required this.series});
  final List<MonthlyRevenue> series;
  String compact(int value) {
    if (value >= 1000000000) {
      return '${(value / 1000000000).toStringAsFixed(1)} tỷ';
    }
    if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)} tr';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(0)} nghìn';
    return '$value';
  }

  @override
  Widget build(BuildContext context) {
    if (series.isEmpty || series.every((p) => p.amount == 0)) {
      return const SizedBox(
          height: 180,
          child: Center(
              child: Text('Chưa có khoản thu trong 6 tháng gần đây.',
                  textAlign: TextAlign.center)));
    }
    final peak =
        series.fold<int>(0, (sum, p) => p.amount > sum ? p.amount : sum);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Tiền thực thu theo ngày thanh toán',
          style: TextStyle(fontSize: 12, color: context.colors.textSecondary)),
      const SizedBox(height: 18),
      SizedBox(
          height: 210,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var i = 0; i < series.length; i++)
              Expanded(
                  child: Tooltip(
                message:
                    'Tháng ${series[i].month.month}/${series[i].month.year}: ${formatCurrency(series[i].amount)}',
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(compact(series[i].amount),
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: context.colors.textPrimary))),
                          const SizedBox(height: 8),
                          Container(
                              height: series[i].amount == 0
                                  ? 2
                                  : 140 * series[i].amount / peak,
                              constraints: const BoxConstraints(maxWidth: 60),
                              decoration: BoxDecoration(
                                  color: i == series.length - 1
                                      ? context.colors.primary
                                      : context.colors.primarySoft,
                                  borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(6)))),
                          const SizedBox(height: 10),
                          Text('T${series[i].month.month}',
                              style: TextStyle(
                                  fontSize: 11,
                                  color: context.colors.textSecondary)),
                          Text('${series[i].month.year}',
                              style: TextStyle(
                                  fontSize: 9,
                                  color: context.colors.textSecondary)),
                        ])),
              )),
          ])),
    ]);
  }
}
