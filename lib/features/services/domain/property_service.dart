/// Cách tính dịch vụ (cột `billing_type`, enum Postgres
/// `service_billing_type`) — ba giá trị khớp đúng với enum đã tạo sẵn
/// trong `database/supabase_migration.sql`.
///
/// Đây CHỈ là nhãn hiển thị + gợi ý số lượng mặc định khi gán dịch vụ
/// vào một hợp đồng (xem `ContractServicesDialog`) — số tiền thực tế
/// luôn tính bằng `contract_services.quantity × property_services.unit_price`
/// (xem `ContractServiceView.amount` và
/// `BillingRepository._fetchContractServiceItems`), để chủ nhà toàn
/// quyền tự điều chỉnh số lượng cho đúng thực tế (ví dụ phòng có 2 xe
/// máy, 3 người ở) mà không cần sửa schema hay thêm logic tính riêng
/// cho từng loại.
enum ServiceBillingType {
  perRoom('per_room', 'Theo phòng', 'phòng'),
  perPerson('per_person', 'Theo người', 'người'),
  perVehicle('per_vehicle', 'Theo xe', 'xe');

  const ServiceBillingType(this.dbValue, this.label, this.unitLabel);

  final String dbValue;
  final String label;
  final String unitLabel;

  static ServiceBillingType fromDb(String value) {
    return ServiceBillingType.values.firstWhere(
      (t) => t.dbValue == value,
      orElse: () => ServiceBillingType.perRoom,
    );
  }
}

/// Một dịch vụ trong "danh mục dịch vụ" của nhà trọ (bảng
/// `property_services`) — ví dụ wifi, gửi xe, vệ sinh chung, thang máy.
/// [unitPrice] là đơn giá cho MỖI đơn vị theo [billingType] (mỗi
/// phòng/người/xe), không phải tổng tiền cho cả phòng.
///
/// Dịch vụ không dùng nữa nên chuyển [isActive] thành `false` thay vì
/// xóa khỏi danh mục: xóa thật sẽ bị Postgres từ chối (lỗi khóa ngoại)
/// nếu đã có hợp đồng nào đang gán dịch vụ này — xem
/// `ServiceRepository.deleteService`.
class PropertyService {
  const PropertyService({
    required this.id,
    required this.propertyId,
    required this.name,
    required this.unitPrice,
    required this.billingType,
    required this.isActive,
    required this.createdAt,
  });

  final String id;
  final String propertyId;
  final String name;
  final int unitPrice;
  final ServiceBillingType billingType;
  final bool isActive;
  final DateTime createdAt;

  factory PropertyService.fromJson(Map<String, dynamic> json) {
    return PropertyService(
      id: json['id'] as String,
      propertyId: json['property_id'] as String,
      name: json['name'] as String,
      unitPrice: _asInt(json['unit_price']),
      billingType: ServiceBillingType.fromDb(
        json['billing_type'] as String? ?? 'per_room',
      ),
      isActive: json['is_active'] as bool? ?? true,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.parse(value);
    return 0;
  }
}
