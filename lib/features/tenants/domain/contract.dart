/// Trạng thái hợp đồng (cột `status`, enum Postgres `contract_status`).
enum ContractStatus {
  active('active', 'Đang hiệu lực'),
  ended('ended', 'Đã kết thúc');

  const ContractStatus(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static ContractStatus fromDb(String value) {
    return ContractStatus.values.firstWhere(
      (s) => s.dbValue == value,
      orElse: () => ContractStatus.active,
    );
  }
}

/// Trạng thái tiền cọc (cột `deposit_status`, enum Postgres
/// `deposit_status`) — do trigger `recalc_deposit_status_after_payment`
/// (`database/deposit_refund_sync.sql`) tự tính lại mỗi khi có khoản
/// `payments.kind = 'deposit_refund'`, KHÔNG set tay từ Flutter. Xem
/// `DepositDialog` (luồng thu/hoàn tiền cọc).
enum DepositStatus {
  held('held', 'Đang giữ cọc'),
  partiallyRefunded('partially_refunded', 'Đã hoàn một phần'),
  refunded('refunded', 'Đã hoàn đủ');

  const DepositStatus(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static DepositStatus fromDb(String value) {
    return DepositStatus.values.firstWhere(
      (s) => s.dbValue == value,
      orElse: () => DepositStatus.held,
    );
  }
}

/// Một người trong hợp đồng (bảng `contract_tenants` nối với `tenants`).
class ContractTenantInfo {
  const ContractTenantInfo({
    required this.tenantId,
    required this.fullName,
    this.phone,
    required this.isRepresentative,
    this.deleted = false,
    this.movedOut = false,
  });

  /// Hồ sơ đã bị xóa mềm nhưng vẫn gắn trong hợp đồng: không thể cấp tài khoản.
  final bool deleted;

  /// Đã ghi nhận chuyển ra khỏi hợp đồng này (`moved_out_at`).
  final bool movedOut;
  final String tenantId;
  final String fullName;
  final String? phone;
  final bool isRepresentative;

  factory ContractTenantInfo.fromJson(Map<String, dynamic> json) {
    final tenant = json['tenants'] as Map<String, dynamic>?;
    return ContractTenantInfo(
      tenantId: json['tenant_id'] as String,
      fullName: tenant?['full_name'] as String? ?? '(không rõ)',
      phone: tenant?['phone'] as String?,
      isRepresentative: json['is_representative'] as bool? ?? false,
      deleted: tenant?['deleted_at'] != null,
      movedOut: json['moved_out_at'] != null,
    );
  }
}

/// Model đọc (read model) cho một hợp đồng, đã gộp sẵn thông tin mã
/// phòng (từ `rooms`) và danh sách người thuê (từ `contract_tenants` +
/// `tenants`) để hiển thị trực tiếp lên UI mà không cần query thêm.
///
/// Cột `bigint` (`monthly_rent`, `deposit_amount`) có thể trả về dưới
/// dạng int/num/String tùy driver — dùng `_asInt` để parse an toàn,
/// giống cách `Room` đã làm.
class ContractView {
  const ContractView({
    required this.id,
    required this.roomId,
    required this.roomCode,
    required this.startDate,
    this.endDate,
    required this.monthlyRent,
    required this.depositAmount,
    required this.depositStatus,
    this.billingDay,
    required this.status,
    this.endedAt,
    required this.tenants,
    this.tenantSignature,
    this.landlordSignature,
    this.signedAt,
  });

  final String id;
  final String roomId;
  final String roomCode;
  final DateTime startDate;
  final DateTime? endDate;
  final int monthlyRent;
  final int depositAmount;
  final DepositStatus depositStatus;
  final int? billingDay;
  final ContractStatus status;
  final DateTime? endedAt;
  final List<ContractTenantInfo> tenants;

  /// Ảnh chữ ký (PNG, mã hóa base64) của người thuê/chủ trọ ký vào hợp
  /// đồng — xem `lib/shared/widgets/signature_pad.dart` và
  /// `ContractRepository.signContract`. `null` nếu bên đó chưa ký.
  final String? tenantSignature;
  final String? landlordSignature;
  final DateTime? signedAt;

  bool get isFullySigned =>
      tenantSignature != null && landlordSignature != null;

  String get tenantNamesDisplay => tenants.isEmpty
      ? '(chưa có người thuê)'
      : tenants.map((t) => t.fullName).join(', ');

  static int _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  factory ContractView.fromJson(Map<String, dynamic> json) {
    final room = json['rooms'] as Map<String, dynamic>?;
    final tenantRows = (json['contract_tenants'] as List<dynamic>? ?? [])
        .map((row) => ContractTenantInfo.fromJson(row as Map<String, dynamic>))
        .toList();

    return ContractView(
      id: json['id'] as String,
      roomId: json['room_id'] as String,
      roomCode: room?['code'] as String? ?? '(?)',
      startDate: DateTime.parse(json['start_date'] as String),
      endDate: json['end_date'] != null
          ? DateTime.parse(json['end_date'] as String)
          : null,
      monthlyRent: _asInt(json['monthly_rent']),
      depositAmount: _asInt(json['deposit_amount']),
      depositStatus:
          DepositStatus.fromDb(json['deposit_status'] as String? ?? 'held'),
      billingDay:
          json['billing_day'] != null ? _asInt(json['billing_day']) : null,
      status: ContractStatus.fromDb(json['status'] as String),
      endedAt: json['ended_at'] != null
          ? DateTime.parse(json['ended_at'] as String)
          : null,
      tenants: tenantRows,
      tenantSignature: json['tenant_signature'] as String?,
      landlordSignature: json['landlord_signature'] as String?,
      signedAt: json['signed_at'] != null
          ? DateTime.parse(json['signed_at'] as String)
          : null,
    );
  }
}
