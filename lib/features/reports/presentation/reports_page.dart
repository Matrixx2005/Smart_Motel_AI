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
import '../../properties/application/multi_property_providers.dart';
import '../../properties/application/property_providers.dart';
import '../../properties/domain/property_summary.dart';
import '../../rooms/application/room_providers.dart';
import '../../rooms/domain/room.dart';
import 'profit_section.dart';

/// Trang "Báo cáo": thống kê phòng, doanh thu 6 tháng, lãi lỗ theo tháng
/// (phải thu, đã thu, chi phí, lợi nhuận, lấp đầy), chi phí theo loại, công nợ
/// và so sánh các nhà trọ. Nút "Xuất Excel" tải file .xlsx nhiều trang tính.
class ReportsPage extends ConsumerWidget {
  const ReportsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final property = ref.watch(currentPropertyProvider);
    final canExport = ref.watch(roomsProvider).hasValue &&
        ref.watch(dashboardStatsProvider).hasValue;

    return Scaffold(
      appBar: WorkspaceAppBar(
        title: const Text('Báo cáo'),
        actions: [
          if (property != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                key: const ValueKey('report-export-excel'),
                onPressed:
                    canExport ? () => exportReportExcel(context, ref) : null,
                icon: const Icon(AppIcons.download),
                label: const Text('Xuất Excel'),
              ),
            ),
        ],
      ),
      body: property == null
          ? const Center(child: Text('Bạn chưa có nhà trọ nào.'))
          : const _ReportsBody(),
    );
  }
}

class _ReportsBody extends ConsumerWidget {
  const _ReportsBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roomsAsync = ref.watch(roomsProvider);
    final statsAsync = ref.watch(dashboardStatsProvider);
    final revenueAsync = ref.watch(revenueSeriesProvider);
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
          const ProfitSection(),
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
