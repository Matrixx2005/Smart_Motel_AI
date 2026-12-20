import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../billing/application/billing_providers.dart';
import '../../billing/data/billing_repository.dart';
import '../../expenses/application/expense_providers.dart';
import '../../properties/application/property_providers.dart';
import '../../rooms/application/room_providers.dart';
import '../../rooms/domain/room.dart';
import '../../tenants/application/contract_providers.dart';
import '../../tenants/domain/contract.dart';
import '../../expenses/domain/expense.dart';
import '../domain/profit_report.dart';

/// Báo cáo lãi lỗ [months] tháng gần nhất (tính cả tháng này).
final profitReportProvider =
    FutureProvider.autoDispose.family<ProfitReport?, int>((ref, months) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return null;
  final now = DateTime.now();
  final to = DateTime(now.year, now.month);
  final from = DateTime(now.year, now.month - months + 1);
  final billing = ref.watch(billingRepositoryProvider);
  final results = await Future.wait([
    billing.fetchBilledByMonth(propertyId: property.id, from: from, to: to),
    billing.fetchRevenueSeries(propertyId: property.id, months: months),
    ref.watch(expenseRepositoryProvider).fetchExpensesBetween(
        propertyId: property.id,
        from: from,
        until: DateTime(to.year, to.month + 1)),
    ref.watch(contractsProvider.future),
    ref.watch(roomsProvider.future),
  ]);
  final revenue = results[1] as List<MonthlyRevenue>;
  final rooms = results[4] as List<Room>;
  final roomIds = {for (final r in rooms) r.id};
  // Chỉ tính phòng còn tồn tại, để tỷ lệ lấp đầy không vượt 100%.
  final contracts = [
    for (final c in results[3] as List<ContractView>)
      if (roomIds.contains(c.roomId)) c,
  ];
  return buildProfitReport(
    to: to,
    months: months,
    billed: results[0] as Map<DateTime, int>,
    collected: {
      for (final r in revenue) DateTime(r.month.year, r.month.month): r.amount
    },
    expenses: results[2] as List<Expense>,
    contracts: [
      for (final c in contracts)
        (
          roomId: c.roomId,
          start: c.startDate,
          end: c.status == ContractStatus.ended
              ? (c.endedAt ?? c.endDate)
              : null,
        ),
    ],
    totalRooms: rooms.length,
  );
});
