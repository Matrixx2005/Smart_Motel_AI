/// Loại phụ lục (cột `amendment_type`, enum Postgres
/// `contract_amendment_type` — xem `database/contract_amendments.sql`).
enum AmendmentType {
  rentChange('rent_change', 'Đổi giá thuê'),
  termChange('term_change', 'Đổi thời hạn'),
  tenantChange('tenant_change', 'Đổi người thuê'),
  other('other', 'Khác');

  const AmendmentType(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static AmendmentType fromDb(String value) {
    return AmendmentType.values.firstWhere(
      (t) => t.dbValue == value,
      orElse: () => AmendmentType.other,
    );
  }
}

/// Một lần thay đổi điều khoản của hợp đồng (bảng `contract_amendments`)
/// — ví dụ đổi giá thuê, đổi thời hạn — ghi lại GIÁ TRỊ CŨ/MỚI để tra
/// cứu lịch sử, khác với "Gia hạn" (chỉ đổi `contracts.end_date` trực
/// tiếp, không giữ lại lịch sử).
class ContractAmendment {
  const ContractAmendment({
    required this.id,
    required this.contractId,
    required this.amendmentType,
    required this.effectiveDate,
    required this.description,
    this.oldMonthlyRent,
    this.newMonthlyRent,
    this.oldEndDate,
    this.newEndDate,
  });

  final String id;
  final String contractId;
  final AmendmentType amendmentType;
  final DateTime effectiveDate;
  final String description;
  final int? oldMonthlyRent;
  final int? newMonthlyRent;
  final DateTime? oldEndDate;
  final DateTime? newEndDate;

  factory ContractAmendment.fromJson(Map<String, dynamic> json) {
    return ContractAmendment(
      id: json['id'] as String,
      contractId: json['contract_id'] as String,
      amendmentType: AmendmentType.fromDb(json['amendment_type'] as String),
      effectiveDate: DateTime.parse(json['effective_date'] as String),
      description: json['description'] as String,
      oldMonthlyRent: _asIntOrNull(json['old_monthly_rent']),
      newMonthlyRent: _asIntOrNull(json['new_monthly_rent']),
      oldEndDate: json['old_end_date'] != null
          ? DateTime.parse(json['old_end_date'] as String)
          : null,
      newEndDate: json['new_end_date'] != null
          ? DateTime.parse(json['new_end_date'] as String)
          : null,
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
