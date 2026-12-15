import 'package:supabase_flutter/supabase_flutter.dart';

import '../../billing/data/billing_repository.dart';
import '../../expenses/data/expense_repository.dart';
import '../../rooms/data/room_repository.dart';
import '../../rooms/domain/room.dart';
import '../domain/property.dart';
import '../domain/property_summary.dart';

/// Tổng hợp số liệu NHIỀU nhà trọ cùng lúc — dùng cho Dashboard tổng
/// hợp (`PropertiesPage`) và bảng so sánh hiệu quả giữa các nhà trọ ở
/// trang Báo cáo (xem mục "Vận hành nhiều nhà trọ").
///
/// KHÔNG thêm bảng/RPC mới — chỉ gọi lại 3 repository đã có cho TỪNG
/// nhà trọ rồi gộp kết quả ở client, vì mỗi nhà trọ vẫn cần 1 câu
/// query riêng (RLS lọc theo `property_id`, Postgres không có cách
/// "group by nhiều property cùng lúc" qua PostgREST đơn giản hơn gọi
/// tuần tự với vài nhà trọ — chủ nhà trọ hiếm khi quản lý quá chục
/// nhà trọ nên không đáng lo hiệu năng).
class MultiPropertyRepository {
  MultiPropertyRepository(this._client);

  final SupabaseClient _client;

  Future<PropertySummary> fetchSummary(Property property) async {
    final billingRepo = BillingRepository(_client);
    final expenseRepo = ExpenseRepository(_client);
    final roomRepo = RoomRepository(_client);

    final now = DateTime.now();
    final results = await Future.wait([
      billingRepo.fetchDashboardStats(property.id),
      expenseRepo.fetchMonthlyTotal(propertyId: property.id, periodMonth: now),
      roomRepo.fetchRooms(property.id),
    ]);

    final stats = results[0] as DashboardStats;
    final expenseThisMonth = results[1] as int;
    final rooms = results[2] as List<Room>;
    final occupied = rooms.where((r) => r.status == RoomStatus.occupied).length;

    return PropertySummary(
      propertyId: property.id,
      propertyName: property.name,
      revenueThisMonth: stats.revenueThisMonth,
      expenseThisMonth: expenseThisMonth,
      outstandingDebt: stats.outstandingDebt,
      totalRooms: rooms.length,
      occupiedRooms: occupied,
    );
  }

  /// Gọi [fetchSummary] cho TỪNG nhà trọ trong [properties], giữ đúng
  /// thứ tự đầu vào. Một nhà trọ lỗi (ví dụ mất mạng giữa chừng) không
  /// chặn các nhà trọ còn lại — trả về summary rỗng (toàn số 0) cho
  /// nhà trọ đó thay vì làm vỡ cả danh sách.
  Future<List<PropertySummary>> fetchSummaries(
      List<Property> properties) async {
    final summaries = <PropertySummary>[];
    for (final property in properties) {
      try {
        summaries.add(await fetchSummary(property));
      } catch (_) {
        summaries.add(PropertySummary(
          propertyId: property.id,
          propertyName: property.name,
          revenueThisMonth: 0,
          expenseThisMonth: 0,
          outstandingDebt: 0,
          totalRooms: 0,
          occupiedRooms: 0,
        ));
      }
    }
    return summaries;
  }
}
