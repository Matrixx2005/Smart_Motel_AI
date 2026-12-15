import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../../billing/application/billing_providers.dart' show normalizePeriod;
import '../../properties/application/property_providers.dart';
import '../data/expense_repository.dart';
import '../domain/expense.dart';

final expenseRepositoryProvider = Provider<ExpenseRepository>((ref) {
  return ExpenseRepository(ref.watch(supabaseClientProvider));
});

/// Toàn bộ chi phí trong kỳ [periodMonth] của nhà trọ đang chọn — dùng
/// cho trang Chi phí. Sau khi thêm/sửa/xóa, gọi
/// `ref.invalidate(expensesForMonthProvider(period))` để tải lại, và
/// cả `monthlyExpenseTotalProvider`/`expenseSeriesProvider` vì cùng
/// phụ thuộc bảng `expenses`.
final expensesForMonthProvider =
    FutureProvider.family<List<Expense>, DateTime>((ref, periodMonth) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return [];
  return ref.watch(expenseRepositoryProvider).fetchExpensesForMonth(
        propertyId: property.id,
        periodMonth: normalizePeriod(periodMonth),
      );
});

/// Tổng chi phí THÁNG NÀY — dùng cho thẻ "Lợi nhuận tháng này" ở
/// Dashboard (ghép với `dashboardStatsProvider.revenueThisMonth`).
final monthlyExpenseTotalProvider = FutureProvider<int>((ref) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return 0;
  return ref.watch(expenseRepositoryProvider).fetchMonthlyTotal(
        propertyId: property.id,
        periodMonth: DateTime.now(),
      );
});

/// Chi phí 6 tháng gần nhất — dùng ghép với `revenueSeriesProvider`
/// (cùng độ dài, cùng index theo tháng) để vẽ biểu đồ Doanh thu - Chi
/// phí - Lợi nhuận ở trang Báo cáo.
final expenseSeriesProvider = FutureProvider<List<MonthlyExpense>>((ref) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return [];
  return ref
      .watch(expenseRepositoryProvider)
      .fetchExpenseSeries(propertyId: property.id);
});
