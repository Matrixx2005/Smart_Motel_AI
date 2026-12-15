import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/contract_template.dart';

/// Lỗi nghiệp vụ khi thao tác mẫu hợp đồng.
class ContractTemplateValidationException implements Exception {
  const ContractTemplateValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thao tác dữ liệu cho bảng `contract_templates` — xem
/// `database/contract_templates.sql` (1 nhà trọ có tối đa 1 mẫu, chỉ
/// owner/manager sửa được, mọi thành viên xem được).
class ContractTemplateRepository {
  ContractTemplateRepository(this._client);

  final SupabaseClient _client;

  /// Trả về mẫu đã lưu, hoặc `null` nếu nhà trọ chưa tự soạn mẫu nào
  /// (khi đó UI dùng [defaultContractTemplateContent] để xem trước).
  Future<ContractTemplate?> fetchTemplate(String propertyId) async {
    final rows = await _client
        .from('contract_templates')
        .select()
        .eq('property_id', propertyId)
        .limit(1);
    final list = rows as List;
    if (list.isEmpty) return null;
    return ContractTemplate.fromJson(list.first as Map<String, dynamic>);
  }

  Future<void> saveTemplate(
      {required String propertyId, required String content}) async {
    if (content.trim().isEmpty) {
      throw const ContractTemplateValidationException(
          'Nội dung mẫu không được để trống.');
    }
    await _client.from('contract_templates').upsert({
      'property_id': propertyId,
      'content': content,
      'updated_by': _client.auth.currentUser?.id,
    });
  }

  /// Sao chép mẫu hợp đồng từ nhà trọ [sourcePropertyId] sang nhà trọ
  /// [targetPropertyId] — dùng cho tính năng "Sao chép cấu hình" giữa
  /// các nhà trọ của cùng một chủ (xem `PropertiesPage`). Nếu nhà trọ
  /// nguồn chưa tự soạn mẫu riêng, sao chép [defaultContractTemplateContent]
  /// (coi như đang dùng mẫu mặc định). GHI ĐÈ mẫu hiện có của nhà trọ
  /// đích nếu đã có — người dùng cần được hỏi xác nhận trước khi gọi
  /// hàm này (xem dialog gọi hàm).
  Future<void> copyTemplateTo({
    required String sourcePropertyId,
    required String targetPropertyId,
  }) async {
    final source = await fetchTemplate(sourcePropertyId);
    await saveTemplate(
      propertyId: targetPropertyId,
      content: source?.content ?? defaultContractTemplateContent,
    );
  }
}
