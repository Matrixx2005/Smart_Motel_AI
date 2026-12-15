/// Danh mục chi phí (cột `category`, enum Postgres `expense_category`
/// — xem `database/expenses.sql`). Nhãn hiển thị bằng tiếng Việt, icon
/// gợi ý để trang Chi phí vẽ chip màu (xem `ExpensesPage`).
enum ExpenseCategory {
  electricityCommon('electricity_common', 'Điện khu chung'),
  waterCommon('water_common', 'Nước khu chung'),
  repair('repair', 'Sửa chữa, bảo trì'),
  salary('salary', 'Lương nhân viên'),
  tax('tax', 'Thuế, phí'),
  cleaning('cleaning', 'Vệ sinh chung'),
  internet('internet', 'Internet, wifi tổng'),
  other('other', 'Khác');

  const ExpenseCategory(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static ExpenseCategory fromDb(String value) {
    return ExpenseCategory.values.firstWhere(
      (c) => c.dbValue == value,
      orElse: () => ExpenseCategory.other,
    );
  }
}

/// Một khoản chi phí của nhà trọ (bảng `expenses`) — ví dụ "Sửa máy
/// bơm nước tầng 2", "Tiền điện khu chung tháng 10". Độc lập với
/// `invoices`/`payments`: không gắn với phòng hay hợp đồng cụ thể,
/// chỉ gắn với nhà trọ và một ngày phát sinh — dùng để trang Báo cáo
/// tính Lợi nhuận = Doanh thu - Chi phí theo từng tháng.
class Expense {
  const Expense({
    required this.id,
    required this.propertyId,
    required this.category,
    required this.description,
    required this.amount,
    required this.expenseDate,
    this.createdBy,
  });

  final String id;
  final String propertyId;
  final ExpenseCategory category;
  final String description;
  final int amount;
  final DateTime expenseDate;
  final String? createdBy;

  factory Expense.fromJson(Map<String, dynamic> json) {
    return Expense(
      id: json['id'] as String,
      propertyId: json['property_id'] as String,
      category: ExpenseCategory.fromDb(
        json['category'] as String? ?? 'other',
      ),
      description: json['description'] as String,
      amount: _asInt(json['amount']),
      expenseDate: DateTime.parse(json['expense_date'] as String),
      createdBy: json['created_by'] as String?,
    );
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.parse(value);
    return 0;
  }
}

/// Tổng chi phí của MỘT tháng — một điểm dữ liệu trong biểu đồ/so
/// sánh doanh thu-chi phí ở trang Báo cáo. Cùng hình dạng với
/// `MonthlyRevenue` (xem `features/billing`) để hai danh sách luôn
/// khớp index theo tháng khi ghép tính lợi nhuận.
class MonthlyExpense {
  const MonthlyExpense({required this.month, required this.amount});

  /// Luôn là ngày 1 đầu tháng (giờ local).
  final DateTime month;

  /// Tổng `expenses.amount` có `expense_date` rơi vào tháng này.
  final int amount;
}
