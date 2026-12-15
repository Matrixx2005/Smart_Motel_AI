import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/contract_amendment.dart';

/// Lỗi nghiệp vụ khi thao tác phụ lục hợp đồng.
class ContractAmendmentValidationException implements Exception {
  const ContractAmendmentValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thao tác dữ liệu cho bảng `contract_amendments` — xem
/// `database/contract_amendments.sql` (chỉ owner/manager thêm/xóa
/// được, mọi thành viên nhà trọ xem được).
class ContractAmendmentRepository {
  ContractAmendmentRepository(this._client);

  final SupabaseClient _client;

  Future<List<ContractAmendment>> fetchAmendments(String contractId) async {
    final rows = await _client
        .from('contract_amendments')
        .select()
        .eq('contract_id', contractId)
        .order('effective_date', ascending: false);

    return (rows as List)
        .map((row) => ContractAmendment.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  Future<void> createAmendment({
    required String contractId,
    required AmendmentType amendmentType,
    required DateTime effectiveDate,
    required String description,
    int? oldMonthlyRent,
    int? newMonthlyRent,
    DateTime? oldEndDate,
    DateTime? newEndDate,
  }) async {
    if (description.trim().isEmpty) {
      throw const ContractAmendmentValidationException(
          'Mô tả không được để trống.');
    }
    await _client.from('contract_amendments').insert({
      'contract_id': contractId,
      'amendment_type': amendmentType.dbValue,
      'effective_date': _dateOnly(effectiveDate),
      'description': description.trim(),
      'old_monthly_rent': oldMonthlyRent,
      'new_monthly_rent': newMonthlyRent,
      'old_end_date': oldEndDate == null ? null : _dateOnly(oldEndDate),
      'new_end_date': newEndDate == null ? null : _dateOnly(newEndDate),
      'created_by': _client.auth.currentUser?.id,
    });
  }

  Future<void> deleteAmendment(String amendmentId) async {
    await _client.from('contract_amendments').delete().eq('id', amendmentId);
  }

  static String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}
