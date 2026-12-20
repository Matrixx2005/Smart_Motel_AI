import '../../expenses/domain/expense.dart';

/// Số liệu một tháng trong báo cáo lãi lỗ.
class ProfitMonth {
  const ProfitMonth({
    required this.month,
    required this.billed,
    required this.collected,
    required this.expense,
    required this.occupiedRooms,
    required this.totalRooms,
  });

  final DateTime month;

  /// Tổng hóa đơn lập cho kỳ này (phải thu).
  final int billed;

  /// Tiền thực thu trong tháng (theo ngày thanh toán).
  final int collected;
  final int expense;
  final int occupiedRooms, totalRooms;

  /// Lợi nhuận theo tiền thực thu: đã thu − chi phí.
  int get profit => collected - expense;

  /// Tỷ lệ phòng có hợp đồng trong tháng, 0–100.
  double get occupancy =>
      totalRooms == 0 ? 0 : occupiedRooms * 100 / totalRooms;
}

class ProfitReport {
  const ProfitReport({required this.months, required this.expenseByCategory});
  final List<ProfitMonth> months;

  /// Chi phí cả khoảng theo loại, lớn nhất trước.
  final List<MapEntry<ExpenseCategory, int>> expenseByCategory;

  int get billed => months.fold(0, (s, m) => s + m.billed);
  int get collected => months.fold(0, (s, m) => s + m.collected);
  int get expense => months.fold(0, (s, m) => s + m.expense);
  int get profit => collected - expense;
}

/// Một hợp đồng rút gọn để tính lấp đầy: phòng, ngày bắt đầu, ngày kết thúc
/// thực tế (null = còn hiệu lực).
typedef OccupancySpan = ({String roomId, DateTime start, DateTime? end});

DateTime _month(DateTime d) => DateTime(d.year, d.month);

/// Gộp số liệu thô thành báo cáo [months] tháng, kết thúc ở [to].
ProfitReport buildProfitReport({
  required DateTime to,
  required int months,
  required Map<DateTime, int> billed,
  required Map<DateTime, int> collected,
  required List<Expense> expenses,
  required List<OccupancySpan> contracts,
  required int totalRooms,
}) {
  final end = _month(to);
  final list = <ProfitMonth>[];
  for (var i = months - 1; i >= 0; i--) {
    final m = DateTime(end.year, end.month - i);
    final next = DateTime(m.year, m.month + 1);
    final occupied = {
      for (final c in contracts)
        if (c.start.isBefore(next) && (c.end == null || !c.end!.isBefore(m)))
          c.roomId,
    };
    list.add(ProfitMonth(
      month: m,
      billed: billed[m] ?? 0,
      collected: collected[m] ?? 0,
      expense: expenses
          .where((e) => _month(e.expenseDate) == m)
          .fold(0, (s, e) => s + e.amount),
      occupiedRooms: occupied.length,
      totalRooms: totalRooms,
    ));
  }
  final first = list.first.month;
  final byCategory = <ExpenseCategory, int>{};
  for (final e in expenses) {
    final m = _month(e.expenseDate);
    if (m.isBefore(first) || m.isAfter(end)) continue;
    byCategory[e.category] = (byCategory[e.category] ?? 0) + e.amount;
  }
  final categories = byCategory.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return ProfitReport(months: list, expenseByCategory: categories);
}
