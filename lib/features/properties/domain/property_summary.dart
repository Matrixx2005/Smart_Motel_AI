/// Số liệu tổng hợp CỦA MỘT NHÀ TRỌ trong tháng hiện tại — dùng cho
/// Dashboard tổng hợp nhiều nhà trọ (`PropertiesPage`) và bảng so sánh
/// hiệu quả giữa các nhà trọ ở trang Báo cáo. Gộp số liệu từ 3 nguồn
/// đã có sẵn (không tạo query/bảng mới): `BillingRepository.fetchDashboardStats`
/// (doanh thu + công nợ), `ExpenseRepository.fetchMonthlyTotal` (chi
/// phí), `RoomRepository.fetchRooms` (số phòng/tỷ lệ lấp đầy).
class PropertySummary {
  const PropertySummary({
    required this.propertyId,
    required this.propertyName,
    required this.revenueThisMonth,
    required this.expenseThisMonth,
    required this.outstandingDebt,
    required this.totalRooms,
    required this.occupiedRooms,
  });

  final String propertyId;
  final String propertyName;
  final int revenueThisMonth;
  final int expenseThisMonth;
  final int outstandingDebt;
  final int totalRooms;
  final int occupiedRooms;

  int get profitThisMonth => revenueThisMonth - expenseThisMonth;

  double get occupancyRate =>
      totalRooms == 0 ? 0 : occupiedRooms / totalRooms * 100;
}
