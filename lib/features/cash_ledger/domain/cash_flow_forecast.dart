/// Một điểm dự báo dòng tiền của MỘT tháng tới — xem
/// `CashLedgerRepository`/`cashFlowForecastProvider` để biết cách
/// tính. Cố tình giữ ĐƠN GIẢN (đúng yêu cầu người dùng): không dự báo
/// điện/nước (biến động từng tháng, khó ước lượng đúng), chỉ ước
/// lượng tiền thuê (ổn định, biết trước) và chi phí trung bình gần
/// đây.
class CashFlowForecastPoint {
  const CashFlowForecastPoint({
    required this.month,
    required this.expectedRevenue,
    required this.expectedExpense,
  });

  /// Luôn là ngày 1 đầu tháng (giờ local).
  final DateTime month;

  /// Tổng `monthly_rent` của các hợp đồng ĐANG hiệu lực hiện tại —
  /// giả định tất cả tiếp tục thuê, không tính tăng/giảm số phòng.
  final int expectedRevenue;

  /// Trung bình chi phí thực tế của tối đa 3 tháng gần nhất.
  final int expectedExpense;

  int get expectedProfit => expectedRevenue - expectedExpense;
}
