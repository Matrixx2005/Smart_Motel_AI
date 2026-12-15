import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/property_member.dart';

/// Lỗi nghiệp vụ khi thao tác thành viên — hiển thị trực tiếp cho
/// người dùng (khác với lỗi Postgrest thô, xem `db_error_translator.dart`).
class MemberValidationException implements Exception {
  const MemberValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thao tác dữ liệu cho `property_members` — xem
/// `database/members_rpc.sql` để biết hai hàm RPC `security definer`
/// (`invite_property_member`, `list_property_members`) giải quyết vấn
/// đề tra email -> user_id và đọc email thành viên, việc client
/// KHÔNG tự làm được (bảng `auth.users` không mở cho client đọc).
class MemberRepository {
  MemberRepository(this._client);

  final SupabaseClient _client;

  /// Toàn bộ thành viên của nhà trọ — bất kỳ thành viên nào cũng xem
  /// được (RPC tự kiểm tra bên trong, xem `list_property_members`).
  Future<List<PropertyMember>> fetchMembers(String propertyId) async {
    final rows = await _client.rpc(
      'list_property_members',
      params: {'p_property_id': propertyId},
    );
    return (rows as List)
        .map((row) => PropertyMember.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  /// Mời một người đã có tài khoản (bằng email) vào nhà trọ với vai
  /// trò [role] — hoặc đổi vai trò nếu email đó đã là thành viên. CHỈ
  /// `owner` gọi được (RPC tự chặn, xem `invite_property_member`).
  Future<void> inviteMember({
    required String propertyId,
    required String email,
    required MemberRole role,
  }) async {
    final trimmed = email.trim();
    if (trimmed.isEmpty) {
      throw const MemberValidationException('Email không được để trống.');
    }
    try {
      await _client.rpc('invite_property_member', params: {
        'p_property_id': propertyId,
        'p_email': trimmed,
        'p_role': role.dbValue,
      });
    } on PostgrestException catch (error) {
      throw MemberValidationException(_friendlyMessage(error));
    }
  }

  /// Đổi vai trò một thành viên đã có — chỉ `owner` (policy
  /// `property_members_update`, xem `rls_policies_part2.sql`).
  Future<void> updateRole({
    required String propertyId,
    required String userId,
    required MemberRole role,
  }) async {
    await _client
        .from('property_members')
        .update({'role': role.dbValue})
        .eq('property_id', propertyId)
        .eq('user_id', userId);
  }

  /// Gỡ một thành viên khỏi nhà trọ — chỉ `owner` (policy
  /// `property_members_delete`).
  Future<void> removeMember({
    required String propertyId,
    required String userId,
  }) async {
    await _client
        .from('property_members')
        .delete()
        .eq('property_id', propertyId)
        .eq('user_id', userId);
  }

  /// Vai trò của NGƯỜI DÙNG HIỆN TẠI trong nhà trọ [propertyId], hoặc
  /// `null` nếu chưa đăng nhập/chưa là thành viên. Dùng để ẩn các nút
  /// thao tác mà RLS sẽ từ chối với tài khoản `staff` — xem
  /// `currentMemberRoleProvider`.
  Future<MemberRole?> fetchCurrentRole(String propertyId) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return null;
    final rows = await _client
        .from('property_members')
        .select('role')
        .eq('property_id', propertyId)
        .eq('user_id', userId)
        .limit(1);
    final list = rows as List;
    if (list.isEmpty) return null;
    return MemberRole.fromDb(list.first['role'] as String);
  }

  /// RPC `security definer` không trả mã lỗi Postgres chuẩn qua
  /// `PostgrestException.code` — hàm `raise exception` của
  /// `invite_property_member` tự gắn tiền tố (`FORBIDDEN:`,
  /// `EMAIL_NOT_FOUND:`, `SELF_INVITE:`) vào đầu thông điệp để phân
  /// biệt, xem `database/members_rpc.sql`.
  String _friendlyMessage(PostgrestException error) {
    final message = error.message;
    if (message.contains('EMAIL_NOT_FOUND')) {
      return 'Không tìm thấy tài khoản với email này. Người được mời '
          'cần tự đăng ký tài khoản (trang Đăng ký) trước khi bạn mời.';
    }
    if (message.contains('SELF_INVITE')) {
      return 'Bạn không thể tự mời chính mình.';
    }
    if (message.contains('FORBIDDEN')) {
      return 'Chỉ chủ sở hữu nhà trọ mới được thêm thành viên.';
    }
    return 'Có lỗi xảy ra, vui lòng thử lại. ($message)';
  }
}
