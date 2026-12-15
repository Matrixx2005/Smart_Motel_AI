import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/handover_report.dart';

/// Lỗi nghiệp vụ khi thao tác biên bản bàn giao.
class HandoverValidationException implements Exception {
  const HandoverValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thao tác dữ liệu cho `handover_reports` + `handover_report_items`
/// — xem `database/handover_reports.sql` (chỉ owner/manager tạo/sửa/
/// xóa được, mọi thành viên nhà trọ xem được).
class HandoverRepository {
  HandoverRepository(this._client);

  final SupabaseClient _client;

  Future<List<HandoverReport>> fetchReports(String contractId) async {
    final rows = await _client
        .from('handover_reports')
        .select('*, handover_report_items(*)')
        .eq('contract_id', contractId)
        .order('handover_date', ascending: false);

    return (rows as List)
        .map((row) => HandoverReport.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  Future<String> createReport({
    required String contractId,
    required HandoverType handoverType,
    required DateTime handoverDate,
    String? notes,
    int? compensationAmount,
    required List<HandoverReportItem> items,
  }) async {
    if (items.isEmpty) {
      throw const HandoverValidationException(
          'Cần ít nhất một mục kiểm tra tài sản.');
    }
    final inserted = await _client
        .from('handover_reports')
        .insert({
          'contract_id': contractId,
          'handover_type': handoverType.dbValue,
          'handover_date': _dateOnly(handoverDate),
          'notes': notes,
          'compensation_amount': compensationAmount,
          'created_by': _client.auth.currentUser?.id,
        })
        .select('id')
        .single();

    final reportId = inserted['id'] as String;

    await _client
        .from('handover_report_items')
        .insert(items.map((item) => item.toInsertJson(reportId)).toList());

    return reportId;
  }

  /// Ký biên bản bàn giao — đọc dòng hiện tại để chỉ cập nhật cột chữ
  /// ký của bên đang ký, không ghi đè chữ ký bên kia nếu đã có (cùng
  /// mẫu với `ContractRepository.signContract`).
  Future<void> signReport({
    required String reportId,
    required bool isTenant,
    required String base64Signature,
  }) async {
    await _client.from('handover_reports').update({
      isTenant ? 'tenant_signature' : 'landlord_signature': base64Signature,
    }).eq('id', reportId);
  }

  Future<void> deleteReport(String reportId) async {
    await _client.from('handover_reports').delete().eq('id', reportId);
  }

  static String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}
