import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/property.dart';

class PropertyCreationException implements Exception {
  const PropertyCreationException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Thao tác dữ liệu cho bảng `properties` và `property_members`.
class PropertyRepository {
  PropertyRepository(this._client);

  final SupabaseClient _client;

  /// Danh sách nhà trọ mà người dùng hiện tại là thành viên (owner,
  /// manager hoặc staff). RLS trên bảng `properties` đã tự giới hạn chỉ
  /// trả về property của họ — không cần lọc thêm ở client.
  Future<List<Property>> fetchMyProperties() async {
    final rows = await _client
        .from('properties')
        .select()
        .order('created_at', ascending: true);

    return (rows as List)
        .map((row) => Property.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  /// Tạo nhà và thành viên chủ sở hữu trong cùng một giao dịch database.
  Future<Property> createProperty({
    required String name,
    String? address,
    int defaultBillingDay = 1,
    int defaultDueDay = 10,
  }) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Chưa đăng nhập, không thể tạo nhà trọ.');
    }

    if (name.trim().isEmpty ||
        defaultBillingDay < 1 ||
        defaultBillingDay > 31 ||
        defaultDueDay < 1 ||
        defaultDueDay > 31) {
      throw const PropertyCreationException(
          'Tên hoặc ngày tính tiền không hợp lệ.');
    }
    dynamic result;
    try {
      result = await _client.rpc('create_property_with_owner', params: {
        'p_name': name.trim(),
        'p_address': address?.trim().isEmpty == true ? null : address?.trim(),
        'p_billing_day': defaultBillingDay,
        'p_due_day': defaultDueDay,
      });
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST202' || error.code == '42883') {
        throw const PropertyCreationException(
            'Chưa kích hoạt chức năng tạo nhà trọ. Vui lòng liên hệ quản trị viên để cập nhật hệ thống.');
      }
      rethrow;
    }
    // Accept the single-row response used by either composite or SETOF deployments.
    final row = result is List && result.length == 1 ? result.single : result;
    try {
      return Property.fromJson(Map<String, dynamic>.from(row as Map));
    } catch (_) {
      throw const PropertyCreationException(
          'Chưa xác nhận được kết quả tạo nhà trọ. Vui lòng tải lại danh sách trước khi tạo lại để tránh trùng.');
    }
  }

  /// Cập nhật cấu hình tính tiền nước của nhà trọ. Dùng khi chủ nhà mở
  /// "Cài đặt tính tiền nước" trong tab Hóa đơn.
  ///
  /// [waterPricePerPerson]/[waterFlatPrice] chỉ cần truyền giá trị
  /// tương ứng với [method] đang chọn — cột không dùng tới vẫn được
  /// ghi (thường là cùng giá trị cũ hoặc null) để không mất dữ liệu đã
  /// nhập trước đó nếu người dùng đổi qua đổi lại giữa các cách tính.
  Future<Property> updateWaterBillingSettings({
    required String propertyId,
    required WaterBillingMethod method,
    int? waterPricePerPerson,
    int? waterFlatPrice,
  }) async {
    final row = await _client
        .from('properties')
        .update({
          'water_billing_method': method.dbValue,
          'water_price_per_person': waterPricePerPerson,
          'water_flat_price': waterFlatPrice,
        })
        .eq('id', propertyId)
        .select()
        .single();

    return Property.fromJson(row);
  }

  /// Cập nhật cài đặt cổng người thuê (`/tra-cuu`) — chủ trọ/quản lý
  /// tự chọn có cho người thuê thấy hóa đơn/tiền điện nước/trạng thái
  /// thanh toán/tiền cọc hay không, có nhận yêu cầu/phản hồi qua cổng
  /// hay không, và SĐT liên hệ hiện cho người thuê (không gắn với
  /// [showBilling] vì không phải số liệu tài chính). Xem
  /// `database/tenant_portal_requests.sql` + `tenant_portal_extras.sql`.
  Future<Property> updateTenantPortalSettings({
    required String propertyId,
    required bool showBilling,
    required bool allowRequests,
    String? contactPhone,
  }) async {
    final row = await _client
        .from('properties')
        .update({
          'tenant_portal_show_billing': showBilling,
          'tenant_portal_allow_requests': allowRequests,
          'contact_phone': (contactPhone == null || contactPhone.trim().isEmpty)
              ? null
              : contactPhone.trim(),
        })
        .eq('id', propertyId)
        .select()
        .single();

    return Property.fromJson(row);
  }
}
