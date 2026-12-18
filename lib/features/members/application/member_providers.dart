import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../../properties/application/property_providers.dart';
import '../data/member_repository.dart';
import '../domain/property_member.dart';

final memberRepositoryProvider = Provider<MemberRepository>((ref) {
  return MemberRepository(ref.watch(supabaseClientProvider));
});

/// Toàn bộ thành viên của nhà trọ đang chọn — dùng cho trang "Nhân
/// viên". Sau khi mời/đổi vai trò/gỡ thành viên, gọi
/// `ref.invalidate(propertyMembersProvider)` (và cả
/// `currentMemberRoleProvider` nếu người bị đổi/gỡ có thể là chính
/// mình) để tải lại.
final propertyMembersProvider =
    FutureProvider<List<PropertyMember>>((ref) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return [];
  return ref.watch(memberRepositoryProvider).fetchMembers(property.id);
});

/// Vai trò của NGƯỜI DÙNG HIỆN TẠI trong nhà trọ đang chọn — `null`
/// trong lúc đang tải hoặc khi chưa xác định được (coi như `staff`,
/// phía an toàn hơn: ẩn bớt nút thao tác còn hơn hiện nhầm nút rồi bị
/// RLS từ chối). Toàn bộ trang CRUD trong app dùng provider này để ẩn
/// nút thêm/sửa/xóa khỏi tài khoản `staff` thay vì để RLS âm thầm từ
/// chối với một lỗi khó hiểu — xem `MemberRole.canManage`.
final currentMemberRoleProvider = FutureProvider<MemberRole?>((ref) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return null;
  return ref.watch(memberRepositoryProvider).fetchCurrentRole(property.id);
});

/// Tiện ích: `true` khi vai trò hiện tại được sửa/xóa dữ liệu nghiệp
/// vụ (`owner`/`manager`). Trong lúc đang tải vai trò, mặc định `false`
/// (ẩn nút) — đợi tải xong mới hiện, để tránh nháy nút rồi lại ẩn.
final canManageProvider = Provider<bool>((ref) {
  final role = ref.watch(currentMemberRoleProvider).valueOrNull;
  return role?.canManage ?? false;
});

/// `true` khi người dùng là CHỦ SỞ HỮU nhà trọ đang chọn — quyền riêng
/// như mở khóa chỉ số đã lập hóa đơn. Đang tải thì `false`.
final isOwnerProvider = Provider<bool>((ref) =>
    ref.watch(currentMemberRoleProvider).valueOrNull == MemberRole.owner);

/// Vai trò của NGƯỜI DÙNG HIỆN TẠI trong một nhà trọ CỤ THỂ (theo
/// `propertyId` truyền vào), KHÁC [currentMemberRoleProvider] (luôn
/// theo nhà trọ đang chọn) — dùng cho trang "Nhà trọ" (`PropertiesPage`)
/// khi cần biết vai trò ở TỪNG nhà trọ trong danh sách, không chỉ nhà
/// trọ đang chọn (ví dụ để quyết định có cho "Sao chép cấu hình" từ/
/// đến nhà trọ đó hay không).
final memberRoleForPropertyProvider =
    FutureProvider.family<MemberRole?, String>((ref, propertyId) async {
  return ref.watch(memberRepositoryProvider).fetchCurrentRole(propertyId);
});
