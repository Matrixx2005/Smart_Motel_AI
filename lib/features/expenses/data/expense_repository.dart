import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/expense.dart';

/// Lỗi nghiệp vụ khi thao tác chi phí — hiển thị trực tiếp cho người
/// dùng (khác với lỗi Postgrest thô, xem `db_error_translator.dart`).
class ExpenseValidationException implements Exception {
  const ExpenseValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thao tác dữ liệu cho bảng `expenses` — xem `database/expenses.sql`
/// để biết cấu trúc bảng và RLS (chỉ owner/manager được thêm/sửa/xóa,
/// mọi thành viên nhà trọ xem được).
class ExpenseRepository {
  ExpenseRepository(this._client);

  final SupabaseClient _client;

  /// Toàn bộ chi phí trong kỳ [periodMonth] (một tháng) của nhà trọ,
  /// mới nhất trước — dùng cho trang Chi phí.
  Future<List<Expense>> fetchExpensesForMonth({
    required String propertyId,
    required DateTime periodMonth,
  }) async {
    final start = DateTime(periodMonth.year, periodMonth.month, 1);
    final end = DateTime(periodMonth.year, periodMonth.month + 1, 1);

    final rows = await _client
        .from('expenses')
        .select()
        .eq('property_id', propertyId)
        .gte('expense_date', _dateOnly(start))
        .lt('expense_date', _dateOnly(end))
        .order('expense_date', ascending: false)
        .order('created_at', ascending: false);

    return (rows as List)
        .map((row) => Expense.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  /// Mọi khoản chi từ [from] đến trước [until].
  Future<List<Expense>> fetchExpensesBetween({
    required String propertyId,
    required DateTime from,
    required DateTime until,
  }) async {
    final rows = await _client
        .from('expenses')
        .select()
        .eq('property_id', propertyId)
        .gte('expense_date', _dateOnly(from))
        .lt('expense_date', _dateOnly(until));
    return (rows as List)
        .map((row) => Expense.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  Future<Expense> createExpense({
    required String propertyId,
    required ExpenseCategory category,
    required String description,
    required int amount,
    required DateTime expenseDate,
  }) async {
    _validate(description: description, amount: amount);
    final row = await _client
        .from('expenses')
        .insert({
          'property_id': propertyId,
          'category': category.dbValue,
          'description': description.trim(),
          'amount': amount,
          'expense_date': _dateOnly(expenseDate),
          'created_by': _client.auth.currentUser?.id,
        })
        .select()
        .single();
    return Expense.fromJson(row);
  }

  Future<Expense> updateExpense({
    required String expenseId,
    required ExpenseCategory category,
    required String description,
    required int amount,
    required DateTime expenseDate,
  }) async {
    _validate(description: description, amount: amount);
    final row = await _client
        .from('expenses')
        .update({
          'category': category.dbValue,
          'description': description.trim(),
          'amount': amount,
          'expense_date': _dateOnly(expenseDate),
        })
        .eq('id', expenseId)
        .select()
        .single();
    return Expense.fromJson(row);
  }

  Future<void> deleteExpense(String expenseId) async {
    await _client.from('expenses').delete().eq('id', expenseId);
  }

  /// Tổng chi phí của kỳ [periodMonth] — dùng cho thẻ số liệu Dashboard
  /// (ghép với doanh thu tháng này để ra lợi nhuận tháng này).
  Future<int> fetchMonthlyTotal({
    required String propertyId,
    required DateTime periodMonth,
  }) async {
    final expenses = await fetchExpensesForMonth(
      propertyId: propertyId,
      periodMonth: periodMonth,
    );
    return expenses.fold<int>(0, (sum, e) => sum + e.amount);
  }

  /// Chi phí theo tháng của [months] tháng gần nhất (tính cả tháng
  /// hiện tại), sắp xếp cũ -> mới, cùng quy ước với
  /// `BillingRepository.fetchRevenueSeries` (tháng không có chi phí
  /// nào vẫn có mặt với `amount = 0`) để trang Báo cáo ghép thẳng với
  /// doanh thu theo cùng index mà không cần dò theo tháng.
  Future<List<MonthlyExpense>> fetchExpenseSeries({
    required String propertyId,
    int months = 6,
  }) async {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month - (months - 1), 1);
    final end = DateTime(now.year, now.month + 1, 1);

    final rows = await _client
        .from('expenses')
        .select('amount, expense_date')
        .eq('property_id', propertyId)
        .gte('expense_date', _dateOnly(start))
        .lt('expense_date', _dateOnly(end));

    final totals = <String, int>{};
    for (final row in rows as List) {
      final date = DateTime.parse(row['expense_date'] as String);
      final key = '${date.year}-${date.month}';
      totals[key] = (totals[key] ?? 0) + _asInt(row['amount']);
    }

    return List.generate(months, (i) {
      final period = DateTime(start.year, start.month + i, 1);
      final key = '${period.year}-${period.month}';
      return MonthlyExpense(month: period, amount: totals[key] ?? 0);
    });
  }

  void _validate({required String description, required int amount}) {
    if (description.trim().isEmpty) {
      throw const ExpenseValidationException(
        'Mô tả chi phí không được để trống.',
      );
    }
    if (amount <= 0) {
      throw const ExpenseValidationException(
        'Số tiền phải lớn hơn 0.',
      );
    }
  }

  static String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.parse(value);
    return 0;
  }
}
