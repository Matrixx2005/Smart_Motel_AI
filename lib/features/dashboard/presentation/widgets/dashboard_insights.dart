import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../billing/application/billing_providers.dart';
import '../../../billing/data/billing_repository.dart';
import '../../../rooms/application/room_providers.dart';
import '../../../rooms/domain/room.dart';

class DashboardInsights extends ConsumerWidget {
  const DashboardInsights({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      LayoutBuilder(builder: (context, box) {
        final revenue = Card(
            child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        const Expanded(
                            child: Text('Doanh thu gần đây',
                                style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15))),
                        TextButton(
                            onPressed: () => context.go('/reports'),
                            child: const Text('Xem báo cáo',
                                style: TextStyle(fontSize: 11)))
                      ]),
                      Text('Tiền đã thu trong 6 tháng gần nhất',
                          style: TextStyle(
                              color: context.colors.textSecondary,
                              fontSize: 11)),
                      const SizedBox(height: 20),
                      ref.watch(revenueSeriesProvider).when(
                          loading: () => const SizedBox(
                              height: 160,
                              child:
                                  Center(child: CircularProgressIndicator())),
                          error: (_, __) => SizedBox(
                              height: 160,
                              child: Center(
                                  child: Text('Chưa tải được doanh thu.',
                                      style: TextStyle(
                                          color:
                                              context.colors.textSecondary)))),
                          data: (series) => RevenueMiniChart(series: series)),
                    ])));
        final occupancy = Card(
            child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Tình hình phòng',
                          style: TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 15)),
                      const SizedBox(height: 20),
                      ref.watch(roomsProvider).when(
                          loading: () => const SizedBox(
                              height: 185,
                              child:
                                  Center(child: CircularProgressIndicator())),
                          error: (_, __) => const SizedBox(
                              height: 185,
                              child:
                                  Center(child: Text('Chưa tải được phòng.'))),
                          data: (rooms) {
                            final occupied = rooms
                                .where((r) => r.status == RoomStatus.occupied)
                                .length;
                            final available = rooms
                                .where((r) => r.status == RoomStatus.available)
                                .length;
                            final rate =
                                rooms.isEmpty ? 0.0 : occupied / rooms.length;
                            return Column(children: [
                              Center(
                                  child: SizedBox(
                                      width: 105,
                                      height: 105,
                                      child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            SizedBox.expand(
                                                child:
                                                    CircularProgressIndicator(
                                                        value: rate,
                                                        strokeWidth: 10,
                                                        strokeCap:
                                                            StrokeCap.round,
                                                        color: context
                                                            .colors.primary,
                                                        backgroundColor:
                                                            AppTheme
                                                                .primarySoft)),
                                            Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                      '${(rate * 100).round()}%',
                                                      style: const TextStyle(
                                                          fontSize: 26,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          letterSpacing: -1)),
                                                  const Text('Lấp đầy',
                                                      style: TextStyle(
                                                          fontSize: 10,
                                                          color: AppTheme
                                                              .textSecondary))
                                                ]),
                                          ]))),
                              const SizedBox(height: 22),
                              _RoomLegend('Đang thuê', occupied,
                                  context.colors.primary),
                              const SizedBox(height: 9),
                              _RoomLegend(
                                  'Còn trống', available, context.colors.info),
                              const SizedBox(height: 9),
                              _RoomLegend(
                                  'Đang bảo trì',
                                  rooms.length - occupied - available,
                                  context.colors.warning),
                            ]);
                          }),
                    ])));
        if (box.maxWidth < 760) {
          return Column(
              children: [revenue, const SizedBox(height: 16), occupancy]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 2, child: revenue),
          const SizedBox(width: 16),
          Expanded(child: occupancy)
        ]);
      });
}

class _RoomLegend extends StatelessWidget {
  const _RoomLegend(this.label, this.count, this.color);
  final String label;
  final int count;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(children: [
        Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 8),
        Expanded(
            child: Text(label,
                style: TextStyle(
                    fontSize: 11, color: context.colors.textSecondary))),
        Text('$count',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))
      ]);
}

class RevenueMiniChart extends StatelessWidget {
  const RevenueMiniChart({super.key, required this.series});
  final List<MonthlyRevenue> series;
  @override
  Widget build(BuildContext context) {
    final peak = series.fold<int>(0, (a, b) => a > b.amount ? a : b.amount);
    return SizedBox(
        height: 190,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var i = 0; i < series.length; i++)
            Expanded(
                child: Tooltip(
                    message:
                        'Tháng ${series[i].month.month}: ${formatCurrency(series[i].amount)}',
                    child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (i == series.length - 1)
                                Text(formatCurrency(series[i].amount),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w600,
                                        color: context.colors.primary)),
                              const SizedBox(height: 6),
                              Container(
                                  height: peak == 0
                                      ? 3
                                      : 3 + 125 * series[i].amount / peak,
                                  decoration: BoxDecoration(
                                      color: i == series.length - 1
                                          ? context.colors.primary
                                          : context.colors.primarySoft,
                                      borderRadius: const BorderRadius.vertical(
                                          top: Radius.circular(5)))),
                              const SizedBox(height: 10),
                              Text('T${series[i].month.month}',
                                  style: TextStyle(
                                      color: context.colors.textSecondary,
                                      fontSize: 10)),
                            ])))),
        ]));
  }
}
