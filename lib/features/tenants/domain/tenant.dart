/// Model cho bảng `tenants` (người thuê).
///
/// Lưu ý về quyền sở hữu: khác với `rooms`/`contracts` (gắn với
/// `property_id` qua `rooms`/thành viên nhà trọ), bảng `tenants` hiện
/// dùng RLS theo `owner_id = auth.uid()` — tức một hồ sơ người thuê
/// thuộc về CHỦ TÀI KHOẢN đã tạo nó, không chia sẻ được cho
/// manager/staff khác trong cùng nhà trọ. Với MVP (một chủ nhà, một
/// nhà trọ) điều này không gây vấn đề; nếu sau này có nhiều người
/// quản lý cùng một nhà trọ, cần sửa policy của `tenants` sang kiểu
/// theo `property` giống `rooms`/`contracts`.
class Tenant {
  const Tenant({
    required this.id,
    required this.ownerId,
    required this.fullName,
    this.phone,
    this.idNumberLast4,
    this.hometown,
    this.note,
    required this.createdAt,
  });

  final String id;
  final String ownerId;
  final String fullName;
  final String? phone;
  final String? idNumberLast4;
  final String? hometown;
  final String? note;
  final DateTime createdAt;

  factory Tenant.fromJson(Map<String, dynamic> json) {
    return Tenant(
      id: json['id'] as String,
      ownerId: json['owner_id'] as String,
      fullName: json['full_name'] as String,
      phone: json['phone'] as String?,
      idNumberLast4: json['id_number_last4'] as String?,
      hometown: json['hometown'] as String?,
      note: json['note'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }
}
