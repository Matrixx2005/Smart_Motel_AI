/// Loại biên bản bàn giao (cột `handover_type`, enum Postgres
/// `handover_type` — xem `database/handover_reports.sql`).
enum HandoverType {
  checkIn('check_in', 'Bàn giao nhận phòng'),
  checkOut('check_out', 'Bàn giao trả phòng');

  const HandoverType(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static HandoverType fromDb(String value) {
    return HandoverType.values.firstWhere(
      (t) => t.dbValue == value,
      orElse: () => HandoverType.checkIn,
    );
  }
}

/// Tình trạng tài sản tại thời điểm bàn giao — cột `condition` của
/// `handover_report_items` DÙNG LẠI enum Postgres `room_asset_condition`
/// đã có ở tính năng Kiểm kê tài sản
/// (`lib/features/room_assets/domain/room_asset.dart`), nên các giá trị
/// `dbValue` ở đây PHẢI khớp với `RoomAssetCondition` — khai báo song
/// song (không import chéo) để giữ hai feature độc lập.
enum HandoverItemCondition {
  newItem('new', 'Mới'),
  good('good', 'Tốt'),
  worn('worn', 'Cũ, còn dùng được'),
  damaged('damaged', 'Hư hỏng'),
  missing('missing', 'Mất/thiếu');

  const HandoverItemCondition(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static HandoverItemCondition fromDb(String value) {
    return HandoverItemCondition.values.firstWhere(
      (c) => c.dbValue == value,
      orElse: () => HandoverItemCondition.good,
    );
  }
}

/// Một dòng kiểm tra tài sản trong biên bản bàn giao (bảng
/// `handover_report_items`) — có thể gắn với một `room_asset` cụ thể
/// (`roomAssetId`) hoặc chỉ ghi tên tự do (`assetName`) nếu tài sản
/// chưa có trong kiểm kê.
class HandoverReportItem {
  const HandoverReportItem({
    this.id,
    this.roomAssetId,
    required this.assetName,
    required this.condition,
    this.note,
  });

  final String? id;
  final String? roomAssetId;
  final String assetName;
  final HandoverItemCondition condition;
  final String? note;

  factory HandoverReportItem.fromJson(Map<String, dynamic> json) {
    return HandoverReportItem(
      id: json['id'] as String?,
      roomAssetId: json['room_asset_id'] as String?,
      assetName: json['asset_name'] as String,
      condition: HandoverItemCondition.fromDb(json['condition'] as String),
      note: json['note'] as String?,
    );
  }

  Map<String, dynamic> toInsertJson(String handoverReportId) {
    return {
      'handover_report_id': handoverReportId,
      'room_asset_id': roomAssetId,
      'asset_name': assetName,
      'condition': condition.dbValue,
      'note': note,
    };
  }
}

/// Biên bản bàn giao phòng (bảng `handover_reports`) — lập khi nhận
/// phòng (check-in) hoặc trả phòng (check-out), có danh sách tài sản
/// kèm theo (`items`) và chữ ký hai bên (tái dùng cùng cơ chế base64
/// PNG với `ContractRepository.signContract`).
class HandoverReport {
  const HandoverReport({
    required this.id,
    required this.contractId,
    required this.handoverType,
    required this.handoverDate,
    this.notes,
    this.compensationAmount,
    this.tenantSignature,
    this.landlordSignature,
    required this.items,
  });

  final String id;
  final String contractId;
  final HandoverType handoverType;
  final DateTime handoverDate;
  final String? notes;
  final int? compensationAmount;
  final String? tenantSignature;
  final String? landlordSignature;
  final List<HandoverReportItem> items;

  bool get isFullySigned =>
      tenantSignature != null && landlordSignature != null;

  factory HandoverReport.fromJson(Map<String, dynamic> json) {
    final rawItems = json['handover_report_items'] as List? ?? const [];
    return HandoverReport(
      id: json['id'] as String,
      contractId: json['contract_id'] as String,
      handoverType: HandoverType.fromDb(json['handover_type'] as String),
      handoverDate: DateTime.parse(json['handover_date'] as String),
      notes: json['notes'] as String?,
      compensationAmount: _asIntOrNull(json['compensation_amount']),
      tenantSignature: json['tenant_signature'] as String?,
      landlordSignature: json['landlord_signature'] as String?,
      items: rawItems
          .map(
              (row) => HandoverReportItem.fromJson(row as Map<String, dynamic>))
          .toList(),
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
