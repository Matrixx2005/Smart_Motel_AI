/// Cách tính tiền nước cho cả nhà trọ (chọn 1 trong 3, áp dụng khi tạo
/// hóa đơn — xem `lib/features/billing/data/billing_repository.dart`).
/// Khớp với enum `water_billing_method` trong Postgres.
enum WaterBillingMethod {
  perM3('per_m3', 'Theo số khối (m³) — có đồng hồ nước riêng từng phòng'),
  perPerson('per_person', 'Khoán theo đầu người ở trong phòng'),
  flatPerRoom('flat_per_room', 'Khoán cố định theo phòng');

  const WaterBillingMethod(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static WaterBillingMethod fromDb(String value) {
    return WaterBillingMethod.values.firstWhere(
      (m) => m.dbValue == value,
      orElse: () => WaterBillingMethod.perM3,
    );
  }
}

/// Model ứng với một dòng trong bảng `properties`.
class Property {
  const Property({
    required this.id,
    required this.name,
    required this.ownerId,
    required this.defaultBillingDay,
    required this.defaultDueDay,
    required this.currency,
    required this.createdAt,
    required this.waterBillingMethod,
    required this.tenantPortalShowBilling,
    required this.tenantPortalAllowRequests,
    this.address,
    this.waterPricePerPerson,
    this.waterFlatPrice,
    this.tenantPortalContactPhone,
  });

  final String id;
  final String name;
  final String? address;
  final String ownerId;
  final int defaultBillingDay;
  final int defaultDueDay;
  final String currency;
  final DateTime createdAt;

  /// Cách tính tiền nước đang áp dụng cho nhà trọ này.
  final WaterBillingMethod waterBillingMethod;

  /// Giá mỗi người (đ) — chỉ có ý nghĩa khi [waterBillingMethod] =
  /// [WaterBillingMethod.perPerson].
  final int? waterPricePerPerson;

  /// Giá khoán cố định mỗi phòng (đ) — chỉ có ý nghĩa khi
  /// [waterBillingMethod] = [WaterBillingMethod.flatPerRoom].
  final int? waterFlatPrice;

  /// Cổng tra cứu công khai (`/tra-cuu`) có hiện hóa đơn/tiền điện
  /// nước/trạng thái thanh toán/tiền cọc cho người thuê xem không —
  /// xem `database/tenant_portal_requests.sql`. Mặc định `true` (giữ
  /// hành vi cũ) nếu cột chưa có trên Supabase (chưa chạy migration).
  final bool tenantPortalShowBilling;

  /// Cổng tra cứu có cho người thuê gửi yêu cầu/phản hồi (sửa chữa,
  /// khiếu nại...) không.
  final bool tenantPortalAllowRequests;

  /// SĐT liên hệ hiện LUÔN ở cổng tra cứu (không phải số liệu tài
  /// chính nên không gắn với [tenantPortalShowBilling]) — `null` nếu
  /// chủ trọ chưa nhập.
  final String? tenantPortalContactPhone;

  factory Property.fromJson(Map<String, dynamic> json) {
    return Property(
      id: json['id'] as String,
      name: json['name'] as String,
      address: json['address'] as String?,
      ownerId: json['owner_id'] as String,
      defaultBillingDay: json['default_billing_day'] as int,
      defaultDueDay: json['default_due_day'] as int,
      currency: json['currency'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      waterBillingMethod: WaterBillingMethod.fromDb(
          json['water_billing_method'] as String? ?? 'per_m3'),
      waterPricePerPerson: _asIntOrNull(json['water_price_per_person']),
      waterFlatPrice: _asIntOrNull(json['water_flat_price']),
      tenantPortalShowBilling:
          json['tenant_portal_show_billing'] as bool? ?? true,
      tenantPortalAllowRequests:
          json['tenant_portal_allow_requests'] as bool? ?? true,
      tenantPortalContactPhone: json['contact_phone'] as String?,
    );
  }

  static int? _asIntOrNull(Object? value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }
}
