import 'property_service.dart';

/// Một dịch vụ ĐÃ GÁN vào một hợp đồng cụ thể — đọc từ bảng
/// `contract_services` nối với `property_services` (xem
/// `ServiceRepository.fetchContractServices`). Dùng để hiển thị trong
/// `ContractServicesDialog` và minh họa số tiền sẽ được cộng vào hóa
/// đơn kỳ tới.
///
/// [quantity] là số lượng chủ nhà TỰ NHẬP khi gán dịch vụ (ví dụ 2 xe
/// máy, 3 người dùng gửi xe) — không tự suy ra từ số người đang ở
/// trong phòng, để chủ nhà toàn quyền điều chỉnh khi thực tế thay đổi
/// mà chưa kịp cập nhật hợp đồng/người thuê.
class ContractServiceView {
  const ContractServiceView({
    required this.serviceId,
    required this.serviceName,
    required this.unitPrice,
    required this.billingType,
    required this.quantity,
    required this.isActive,
  });

  final String serviceId;
  final String serviceName;
  final int unitPrice;
  final ServiceBillingType billingType;
  final int quantity;

  /// Dịch vụ gốc (trong danh mục) hiện còn hoạt động hay đã bị chủ nhà
  /// ngừng cung cấp (`property_services.is_active = false`) — nếu
  /// `false`, hóa đơn kỳ tới sẽ KHÔNG còn tính dịch vụ này nữa dù hợp
  /// đồng vẫn còn gán (xem `BillingRepository`), nên UI nên hiển thị rõ
  /// trạng thái này thay vì âm thầm bỏ qua.
  final bool isActive;

  /// Số tiền dịch vụ này sẽ góp vào hóa đơn kỳ tới, nếu còn hoạt động.
  int get amount => unitPrice * quantity;

  factory ContractServiceView.fromJson(Map<String, dynamic> json) {
    final service = json['property_services'] as Map<String, dynamic>?;
    return ContractServiceView(
      serviceId: json['service_id'] as String,
      serviceName: service?['name'] as String? ?? '(dịch vụ đã xóa)',
      unitPrice: _asInt(service?['unit_price']),
      billingType: ServiceBillingType.fromDb(
        service?['billing_type'] as String? ?? 'per_room',
      ),
      quantity: _asInt(json['quantity']),
      isActive: service?['is_active'] as bool? ?? false,
    );
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.parse(value);
    return 0;
  }
}
