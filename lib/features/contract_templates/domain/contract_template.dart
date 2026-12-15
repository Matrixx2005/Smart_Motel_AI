/// Mẫu hợp đồng tùy biến của MỘT nhà trọ (bảng `contract_templates`,
/// 1-1 với `properties` qua `property_id UNIQUE`) — nội dung dạng văn
/// bản thuần có chèn placeholder `{{...}}` (xem
/// `ContractTemplateRenderer`), dùng khi xuất PDF hợp đồng.
class ContractTemplate {
  const ContractTemplate({
    required this.propertyId,
    required this.content,
    this.updatedAt,
  });

  final String propertyId;
  final String content;
  final DateTime? updatedAt;

  factory ContractTemplate.fromJson(Map<String, dynamic> json) {
    return ContractTemplate(
      propertyId: json['property_id'] as String,
      content: json['content'] as String? ?? '',
      updatedAt: json['updated_at'] != null
          ? DateTime.parse(json['updated_at'] as String)
          : null,
    );
  }
}

/// Mẫu hợp đồng mặc định gợi ý khi nhà trọ chưa tự soạn mẫu nào —
/// dùng các placeholder trong [ContractTemplateRenderer.placeholders].
const defaultContractTemplateContent = '''
HỢP ĐỒNG THUÊ PHÒNG TRỌ

Nhà trọ: {{property_name}}
Địa chỉ: {{property_address}}
Ngày lập: {{today_date}}

Bên cho thuê (Bên A): {{property_name}}
Bên thuê (Bên B): {{tenant_name}}

Hai bên thỏa thuận thuê phòng với các điều khoản sau:

Điều 1. Đối tượng hợp đồng
- Phòng số: {{room_code}}
- Thời hạn thuê: từ {{start_date}} đến {{end_date}}

Điều 2. Giá thuê và tiền cọc
- Giá thuê: {{monthly_rent}} / tháng
- Tiền cọc: {{deposit_amount}}

Điều 3. Quyền và nghĩa vụ của hai bên
- Bên A có trách nhiệm đảm bảo phòng trong tình trạng tốt khi giao cho Bên B.
- Bên B có trách nhiệm thanh toán tiền thuê đúng hạn và giữ gìn tài sản trong phòng.

Điều 4. Điều khoản chung
- Hợp đồng có hiệu lực từ ngày ký và có thể được sửa đổi bằng phụ lục hợp đồng.
- Mọi tranh chấp sẽ được hai bên giải quyết trên cơ sở thương lượng.

Bên A (ký tên)                              Bên B (ký tên)
''';
