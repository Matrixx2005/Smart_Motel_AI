import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/contract_service.dart';
import '../domain/property_service.dart';

/// Lỗi nghiệp vụ khi thao tác dịch vụ — hiển thị trực tiếp cho người
/// dùng (khác với lỗi Postgrest thô, xem `db_error_translator.dart`).
class ServiceValidationException implements Exception {
  const ServiceValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thao tác dữ liệu cho `property_services` (danh mục dịch vụ của nhà
/// trọ) và `contract_services` (dịch vụ đã gán vào từng hợp đồng).
class ServiceRepository {
  ServiceRepository(this._client);

  final SupabaseClient _client;

  // -------------------------------------------------------------
  // Danh mục dịch vụ (property_services)
  // -------------------------------------------------------------

  /// Toàn bộ dịch vụ của nhà trọ, CẢ dịch vụ đã ngừng hoạt động — dùng
  /// cho trang quản lý danh mục (cần thấy để bật lại nếu muốn).
  Future<List<PropertyService>> fetchServices(String propertyId) async {
    final rows = await _client
        .from('property_services')
        .select()
        .eq('property_id', propertyId)
        .order('created_at', ascending: true);

    return (rows as List)
        .map((row) => PropertyService.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  Future<PropertyService> createService({
    required String propertyId,
    required String name,
    required int unitPrice,
    required ServiceBillingType billingType,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ServiceValidationException(
        'Tên dịch vụ không được để trống.',
      );
    }
    if (unitPrice < 0) {
      throw const ServiceValidationException('Đơn giá phải từ 0 trở lên.');
    }
    final row = await _client
        .from('property_services')
        .insert({
          'property_id': propertyId,
          'name': trimmed,
          'unit_price': unitPrice,
          'billing_type': billingType.dbValue,
        })
        .select()
        .single();
    return PropertyService.fromJson(row);
  }

  Future<PropertyService> updateService({
    required String serviceId,
    required String name,
    required int unitPrice,
    required ServiceBillingType billingType,
    required bool isActive,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ServiceValidationException(
        'Tên dịch vụ không được để trống.',
      );
    }
    if (unitPrice < 0) {
      throw const ServiceValidationException('Đơn giá phải từ 0 trở lên.');
    }
    final row = await _client
        .from('property_services')
        .update({
          'name': trimmed,
          'unit_price': unitPrice,
          'billing_type': billingType.dbValue,
          'is_active': isActive,
        })
        .eq('id', serviceId)
        .select()
        .single();
    return PropertyService.fromJson(row);
  }

  /// Sao chép TOÀN BỘ dịch vụ ĐANG HOẠT ĐỘNG từ nhà trọ [sourcePropertyId]
  /// sang nhà trọ [targetPropertyId] — dùng cho tính năng "Sao chép cấu
  /// hình" giữa các nhà trọ của cùng một chủ (xem `PropertiesPage`).
  /// Dịch vụ đã ngừng hoạt động (`is_active = false`) KHÔNG sao chép
  /// (không có lý do đem dịch vụ đã bỏ qua nhà trọ mới). Dịch vụ trùng
  /// TÊN (không phân biệt hoa/thường) với dịch vụ đã có ở nhà trọ đích
  /// sẽ bị bỏ qua, tránh tạo hai dịch vụ cùng tên — trả về số lượng đã
  /// thêm mới để UI báo lại cho người dùng.
  Future<int> copyServicesTo({
    required String sourcePropertyId,
    required String targetPropertyId,
  }) async {
    final source = await fetchServices(sourcePropertyId);
    final target = await fetchServices(targetPropertyId);
    final existingNames =
        target.map((s) => s.name.trim().toLowerCase()).toSet();

    final toInsert = source
        .where((s) =>
            s.isActive && !existingNames.contains(s.name.trim().toLowerCase()))
        .map((s) => {
              'property_id': targetPropertyId,
              'name': s.name,
              'unit_price': s.unitPrice,
              'billing_type': s.billingType.dbValue,
            })
        .toList();

    if (toInsert.isEmpty) return 0;
    await _client.from('property_services').insert(toInsert);
    return toInsert.length;
  }

  /// Xóa dịch vụ khỏi danh mục — chỉ thực hiện được khi CHƯA hợp đồng
  /// nào gán dịch vụ này. `contract_services.service_id` tham chiếu
  /// tới `property_services(id)` không có `on delete cascade`, nên
  /// Postgres sẽ từ chối bằng lỗi khóa ngoại (`23503`) nếu đang được
  /// dùng. Trường hợp đó, dịch người dùng sang hướng "Ngừng cung cấp"
  /// (`updateService(isActive: false)`) thay vì xóa thật.
  Future<void> deleteService(String serviceId) async {
    try {
      await _client.from('property_services').delete().eq('id', serviceId);
    } on PostgrestException catch (error) {
      if (error.code == '23503') {
        throw const ServiceValidationException(
          'Dịch vụ này đang được gán cho một hoặc nhiều hợp đồng, không thể xóa. '
          'Hãy chuyển sang "Ngừng cung cấp" thay vì xóa.',
        );
      }
      rethrow;
    }
  }

  // -------------------------------------------------------------
  // Dịch vụ theo hợp đồng (contract_services)
  // -------------------------------------------------------------

  static const _contractServiceSelect =
      'service_id, quantity, property_services(name, unit_price, billing_type, is_active)';

  Future<List<ContractServiceView>> fetchContractServices(
    String contractId,
  ) async {
    final rows = await _client
        .from('contract_services')
        .select(_contractServiceSelect)
        .eq('contract_id', contractId);

    return (rows as List)
        .map(
          (row) => ContractServiceView.fromJson(row as Map<String, dynamic>),
        )
        .toList();
  }

  /// Gán một dịch vụ vào hợp đồng. `(contract_id, service_id)` là khóa
  /// chính của `contract_services`, nên dùng `.upsert()` — gán lại một
  /// dịch vụ đã có sẽ tự cập nhật số lượng thay vì báo lỗi trùng khóa.
  Future<void> assignService({
    required String contractId,
    required String serviceId,
    required int quantity,
  }) async {
    if (quantity < 1) {
      throw const ServiceValidationException('Số lượng phải từ 1 trở lên.');
    }
    await _client.from('contract_services').upsert({
      'contract_id': contractId,
      'service_id': serviceId,
      'quantity': quantity,
    }, onConflict: 'contract_id,service_id');
  }

  Future<void> removeService({
    required String contractId,
    required String serviceId,
  }) async {
    await _client
        .from('contract_services')
        .delete()
        .eq('contract_id', contractId)
        .eq('service_id', serviceId);
  }
}
