import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../../billing/application/billing_providers.dart' show normalizePeriod;
import '../../expenses/application/expense_providers.dart';
import '../../properties/application/property_providers.dart';
import '../../tenants/application/contract_providers.dart';
import '../../tenants/domain/contract.dart';
import '../data/cash_ledger_repository.dart';
import '../domain/cash_flow_forecast.dart';
import '../domain/cash_ledger_entry.dart';

final cashLedgerRepositoryProvider = Provider<CashLedgerRepository>((ref) {
  return CashLedgerRepository(ref.watch(supabaseClientProvider));
});

/// Toàn bộ dòng tiền (thu tiền hóa đơn/cọc, hoàn cọc, chi phí) trong
/// kỳ [periodMonth] của nhà trọ đang chọn — dùng cho trang "Sổ quỹ".
/// Sau khi thêm/sửa chi phí hoặc ghi nhận thanh toán ở nơi khác, gọi
/// `ref.invalidate(cashLedgerProvider(period))` để tải lại.
final cashLedgerProvider =
    FutureProvider.family<List<CashLedgerEntry>, DateTime>(
        (ref, periodMonth) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return [];
  return ref.watch(cashLedgerRepositoryProvider).fetchLedger(
        propertyId: property.id,
        periodMonth: normalizePeriod(periodMonth),
      );
});

/// Dự báo dòng tiền 3 tháng tới của nhà trọ đang chọn — ước lượng ĐƠN
/// GIẢN: thu = tổng tiền thuê của hợp đồng đang hiệu lực (ổn định,
/// biết trước); chi = trung bình chi phí thực tế 3 tháng gần nhất
/// (lấy lại từ `expenseSeriesProvider`, không query thêm). Không dự
/// báo điện/nước vì biến động từng tháng, dễ sai lệch nhiều.
final cashFlowForecastProvider =
    FutureProvider<List<CashFlowForecastPoint>>((ref) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return [];

  final contracts = await ref.watch(contractsProvider.future);
  final expenseSeries = await ref.watch(expenseSeriesProvider.future);

  final expectedRevenue = contracts
      .where((c) => c.status == ContractStatus.active)
      .fold<int>(0, (sum, c) => sum + c.monthlyRent);

  final recentExpenses = expenseSeries.length > 3
      ? expenseSeries.sublist(expenseSeries.length - 3)
      : expenseSeries;
  final avgExpense = recentExpenses.isEmpty
      ? 0
      : recentExpenses.fold<int>(0, (sum, e) => sum + e.amount) ~/
          recentExpenses.length;

  final now = DateTime.now();
  return List.generate(3, (i) {
    final month = DateTime(now.year, now.month + 1 + i, 1);
    return CashFlowForecastPoint(
      month: month,
      expectedRevenue: expectedRevenue,
      expectedExpense: avgExpense,
    );
  });
});
