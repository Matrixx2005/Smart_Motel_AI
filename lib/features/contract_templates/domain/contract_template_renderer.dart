import '../../properties/domain/property.dart';
import '../../tenants/domain/contract.dart';

/// Thay các placeholder `{{...}}` trong mẫu hợp đồng bằng dữ liệu
/// thật của một hợp đồng cụ thể — dùng cho cả xem trước trong dialog
/// cài đặt mẫu và khi xuất PDF (`buildContractPrintHtml`).
///
/// Danh sách placeholder hỗ trợ (cố định, không cần truy vấn thêm vì
/// đã có sẵn từ [ContractView] + [Property]):
/// `{{tenant_name}}`, `{{room_code}}`, `{{monthly_rent}}`,
/// `{{deposit_amount}}`, `{{start_date}}`, `{{end_date}}`,
/// `{{property_name}}`, `{{property_address}}`, `{{today_date}}`.
class ContractTemplateRenderer {
  const ContractTemplateRenderer._();

  static const placeholders = [
    '{{tenant_name}}',
    '{{room_code}}',
    '{{monthly_rent}}',
    '{{deposit_amount}}',
    '{{start_date}}',
    '{{end_date}}',
    '{{property_name}}',
    '{{property_address}}',
    '{{today_date}}',
  ];

  static String _fmtDate(DateTime? d) {
    if (d == null) return '…………………';
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  static String _fmtCurrency(int amount) {
    final s = amount.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buffer.write('.');
      buffer.write(s[i]);
    }
    return '${buffer.toString()} đ';
  }

  static String render({
    required String template,
    required ContractView contract,
    required Property property,
  }) =>
      renderValues(
        template: template,
        tenantName: contract.tenantNamesDisplay,
        roomCode: contract.roomCode,
        monthlyRent: contract.monthlyRent,
        depositAmount: contract.depositAmount,
        startDate: contract.startDate,
        endDate: contract.endDate,
        propertyName: property.name,
        propertyAddress: property.address,
      );

  /// Bản dùng số liệu rời — cho cổng người thuê (không có `ContractView`).
  /// Số tiền `null` (chủ trọ ẩn tài chính) được in thành dấu chấm.
  static String renderValues({
    required String template,
    required String tenantName,
    required String roomCode,
    required int? monthlyRent,
    required int? depositAmount,
    required DateTime startDate,
    required DateTime? endDate,
    required String propertyName,
    String? propertyAddress,
  }) {
    final values = <String, String>{
      '{{tenant_name}}': tenantName,
      '{{room_code}}': roomCode,
      '{{monthly_rent}}':
          monthlyRent == null ? '…………………' : _fmtCurrency(monthlyRent),
      '{{deposit_amount}}':
          depositAmount == null ? '…………………' : _fmtCurrency(depositAmount),
      '{{start_date}}': _fmtDate(startDate),
      '{{end_date}}': _fmtDate(endDate),
      '{{property_name}}': propertyName,
      '{{property_address}}': propertyAddress ?? '',
      '{{today_date}}': _fmtDate(DateTime.now()),
    };

    var result = template;
    for (final entry in values.entries) {
      result = result.replaceAll(entry.key, entry.value);
    }
    return result;
  }
}
