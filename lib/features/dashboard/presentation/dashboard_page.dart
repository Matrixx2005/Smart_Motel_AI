import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/stat_card.dart';
import '../../../shared/widgets/workspace_app_bar.dart';
import '../../billing/application/billing_providers.dart';
import '../../billing/presentation/widgets/payment_reminder_notice.dart';
import '../../expenses/application/expense_providers.dart';
import '../../properties/application/property_providers.dart';
import '../../rooms/application/room_providers.dart';
import '../../rooms/domain/room.dart';
import '../../tenants/presentation/widgets/contract_expiry_notice.dart';
import '../../tenant_requests/presentation/widgets/tenant_request_overview.dart';
import 'widgets/dashboard_insights.dart';
import '../../rooms/presentation/widgets/room_spatial_view.dart';
import '../../rooms/presentation/widgets/room_status_summary.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final properties = ref.watch(myPropertiesProvider);
    final property = ref.watch(currentPropertyProvider);
    return Scaffold(
        appBar: const WorkspaceAppBar(title: Text('Tổng quan')),
        body: properties.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => EmptyState(
              icon: AppIcons.cloudOff,
              title: 'Chưa tải được nhà trọ',
              message: 'Kiểm tra kết nối rồi thử lại.',
              actionLabel: 'Tải lại',
              onAction: () => ref.invalidate(myPropertiesProvider)),
          data: (_) => property == null
              ? EmptyState(
                  icon: AppIcons.homeWork,
                  title: 'Bắt đầu với nhà trọ đầu tiên',
                  message:
                      'Thêm nhà trọ, tạo phòng và quản lý việc cho thuê trong cùng một không gian.',
                  actionLabel: 'Tạo nhà trọ',
                  onAction: () => context.go('/onboarding'))
              : LayoutBuilder(builder: (context, box) {
                  final rooms = ref.watch(roomsProvider);
                  final stats = ref.watch(dashboardStatsProvider);
                  final expense = ref.watch(monthlyExpenseTotalProvider);
                  final date = DateTime.now();
                  return SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(box.maxWidth < 600 ? 16 : 28,
                          8, box.maxWidth < 600 ? 16 : 28, 32),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Icon(AppIcons.apartment,
                                  size: 16, color: context.colors.primary),
                              const SizedBox(width: 8),
                              Expanded(
                                  child: Text(property.address ?? property.name,
                                      style: TextStyle(
                                          color: context.colors.textSecondary,
                                          fontSize: 12))),
                              if (box.maxWidth > 650) ...[
                                const SizedBox(width: 16),
                                Text(
                                    '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: context.colors.textSecondary)),
                              ],
                            ]),
                            const SizedBox(height: 20),
                            Wrap(spacing: 10, runSpacing: 10, children: [
                              FilledButton.icon(
                                  onPressed: () => context.go('/rooms'),
                                  icon: const Icon(AppIcons.addHomeWork,
                                      size: 17),
                                  label: const Text('Thêm phòng')),
                              OutlinedButton.icon(
                                  onPressed: () =>
                                      context.go('/tenants?tab=contracts'),
                                  icon: const Icon(AppIcons.description,
                                      size: 17),
                                  label: const Text('Tạo hợp đồng')),
                              OutlinedButton.icon(
                                  onPressed: () => context.go('/billing'),
                                  icon: const Icon(AppIcons.receiptLong,
                                      size: 17),
                                  label: const Text('Tạo hóa đơn')),
                              OutlinedButton.icon(
                                  onPressed: () => context.go('/expenses'),
                                  icon: const Icon(AppIcons.payments, size: 17),
                                  label: const Text('Ghi chi phí')),
                            ]),
                            const SizedBox(height: 24),
                            GridView(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: box.maxWidth >= 1080
                                            ? 5
                                            : box.maxWidth >= 700
                                                ? 3
                                                : box.maxWidth < 350
                                                    ? 1
                                                    : 2,
                                        mainAxisExtent: 162,
                                        mainAxisSpacing: 14,
                                        crossAxisSpacing: 14),
                                children: [
                                  StatCard(
                                      title: 'Tổng số phòng',
                                      value: rooms.when(
                                          data: (v) => '${v.length}',
                                          loading: () => '…',
                                          error: (_, __) => '—'),
                                      icon: AppIcons.doorFrontDoor),
                                  StatCard(
                                      title: 'Phòng trống',
                                      value: rooms.when(
                                          data: (v) =>
                                              '${v.where((r) => r.status == RoomStatus.available).length}',
                                          loading: () => '…',
                                          error: (_, __) => '—'),
                                      icon: AppIcons.key,
                                      color: context.colors.info),
                                  StatCard(
                                      title: 'Doanh thu tháng này',
                                      value: stats.when(
                                          data: (v) => v == null
                                              ? '—'
                                              : formatCurrency(
                                                  v.revenueThisMonth),
                                          loading: () => '…',
                                          error: (_, __) => '—'),
                                      icon: AppIcons.trendingUp,
                                      color: context.colors.success),
                                  StatCard(
                                      title: 'Công nợ cần thu',
                                      value: stats.when(
                                          data: (v) => v == null
                                              ? '—'
                                              : formatCurrency(
                                                  v.outstandingDebt),
                                          loading: () => '…',
                                          error: (_, __) => '—'),
                                      icon: AppIcons.receipt,
                                      color: context.colors.warning),
                                  StatCard(
                                      title: 'Thu trừ chi tháng này',
                                      value: stats.when(
                                          data: (v) => expense.when(
                                              data: (e) => v == null
                                                  ? '—'
                                                  : formatCurrency(
                                                      v.revenueThisMonth - e),
                                              loading: () => '…',
                                              error: (_, __) => '—'),
                                          loading: () => '…',
                                          error: (_, __) => '—'),
                                      icon: AppIcons.accountBalanceWallet,
                                      color: context.colors.primary),
                                ]),
                            const SizedBox(height: 24),
                            if (rooms.valueOrNull?.isNotEmpty ?? false) ...[
                              RoomSpatialView(
                                rooms: rooms.valueOrNull!,
                                compact: true,
                                onOpen: (room) =>
                                    context.go('/rooms/${room.id}'),
                                detailsBuilder: (context, room) =>
                                    RoomStatusSummary(roomId: room.id),
                              ),
                              const SizedBox(height: 24),
                            ],
                            const DashboardInsights(),
                            const SizedBox(height: 28),
                            const Text('Cần bạn quan tâm',
                                style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -.4)),
                            const SizedBox(height: 5),
                            Text(
                                'Yêu cầu mới, hợp đồng đến hạn và các khoản cần thu.',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: context.colors.textSecondary)),
                            const SizedBox(height: 16),
                            const TenantRequestOverview(),
                            const SizedBox(height: 14),
                            ContractExpiryNotice(
                                listContracts: true,
                                onOpen: () =>
                                    context.go('/tenants?tab=contracts')),
                            const SizedBox(height: 14),
                            PaymentReminderNotice(
                                onOpen: () => context.go('/billing')),
                            const SizedBox(height: 18),
                            TextButton.icon(
                                onPressed: () => context.go('/cash-ledger'),
                                icon:
                                    const Icon(AppIcons.arrowForward, size: 17),
                                label: const Text(
                                    'Mở sổ quỹ và dự báo dòng tiền')),
                          ]));
                }),
        ));
  }
}
