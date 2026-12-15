/// Vai trò thành viên nhà trọ (cột `role`, enum Postgres `member_role`
/// — xem `database/supabase_migration.sql`). Quyết định những gì một
/// tài khoản được LÀM trên dữ liệu của nhà trọ (xem RLS ở
/// `database/rls_policies_part2.sql`):
/// - `owner`/`manager`: xem + sửa + xóa mọi dữ liệu (phòng, hợp đồng,
///   giá, dịch vụ, hóa đơn, chi phí...). Chỉ `owner` mới thêm/sửa/xóa
///   được THÀNH VIÊN (mời nhân viên, đổi vai trò, gỡ thành viên).
/// - `staff`: xem mọi dữ liệu; được ghi chỉ số điện/nước
///   (`meter_readings`) và ghi nhận thu tiền (`payments`), nhưng
///   KHÔNG sửa/xóa được phòng, hợp đồng, giá, dịch vụ, hóa đơn, chi
///   phí, và không xóa được chỉ số/khoản thu đã ghi.
///
/// UI dùng [canManage] để ẩn hẳn các nút thao tác mà RLS sẽ từ chối,
/// thay vì để người dùng bấm rồi nhận lỗi "không có quyền" khó hiểu.
enum MemberRole {
  owner('owner', 'Chủ sở hữu'),
  manager('manager', 'Quản lý'),
  staff('staff', 'Nhân viên');

  const MemberRole(this.dbValue, this.label);

  final String dbValue;
  final String label;

  /// `true` nếu vai trò này được sửa/xóa dữ liệu nghiệp vụ (phòng, hợp
  /// đồng, giá, dịch vụ, hóa đơn, chi phí...) — tức `owner`/`manager`.
  bool get canManage => this != MemberRole.staff;

  /// `true` nếu vai trò này được quản lý THÀNH VIÊN (mời/đổi vai
  /// trò/gỡ) — chỉ `owner`.
  bool get canManageMembers => this == MemberRole.owner;

  static MemberRole fromDb(String value) {
    return MemberRole.values.firstWhere(
      (r) => r.dbValue == value,
      orElse: () => MemberRole.staff,
    );
  }
}

/// Một thành viên của nhà trọ, kèm thông tin liên hệ — khớp kết quả
/// RPC `list_property_members` (xem `database/members_rpc.sql`), KHÔNG
/// khớp trực tiếp bảng `property_members` vì bảng đó không có cột
/// email (email nằm ở `auth.users`, phải đọc qua RPC `security
/// definer` mới lấy được).
class PropertyMember {
  const PropertyMember({
    required this.userId,
    required this.fullName,
    required this.phone,
    required this.email,
    required this.role,
    required this.joinedAt,
  });

  final String userId;
  final String? fullName;
  final String? phone;
  final String email;
  final MemberRole role;
  final DateTime joinedAt;

  factory PropertyMember.fromJson(Map<String, dynamic> json) {
    return PropertyMember(
      userId: json['user_id'] as String,
      fullName: json['full_name'] as String?,
      phone: json['phone'] as String?,
      email: json['email'] as String,
      role: MemberRole.fromDb(json['role'] as String),
      joinedAt: DateTime.parse(json['joined_at'] as String),
    );
  }

  /// Tên hiển thị — dùng họ tên nếu có, không thì dùng email (tên
  /// người dùng thường để trống nếu họ đăng ký nhưng chưa vào trang
  /// hồ sơ để điền, xem `users.full_name`).
  String get displayName =>
      (fullName != null && fullName!.trim().isNotEmpty) ? fullName! : email;
}
