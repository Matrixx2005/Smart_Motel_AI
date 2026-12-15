import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../core/utils/user_error.dart';
import '../../../shared/widgets/workspace_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/db_error_translator.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../auth/application/auth_providers.dart';
import '../../properties/application/property_providers.dart';
import '../application/member_providers.dart';
import '../data/member_repository.dart';
import '../domain/property_member.dart';

AppSemanticColor _roleColor(MemberRole role) {
  switch (role) {
    case MemberRole.owner:
      return AppSemanticColor.info;
    case MemberRole.manager:
      return AppSemanticColor.success;
    case MemberRole.staff:
      return AppSemanticColor.neutral;
  }
}

/// Trang "Nhân viên": danh sách thành viên của nhà trọ + vai trò của
/// từng người. Chỉ `owner` mời được thành viên mới, đổi vai trò, hoặc
/// gỡ thành viên (nút tương ứng ẩn với `manager`/`staff` — xem
/// `MemberRole.canManageMembers`); mọi thành viên khác chỉ xem được
/// danh sách, để biết ai đang cùng quản lý nhà trọ.
class MembersPage extends ConsumerWidget {
  const MembersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final property = ref.watch(currentPropertyProvider);

    if (property == null) {
      return Scaffold(
        appBar: const WorkspaceAppBar(title: Text('Nhân viên')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Bạn cần tạo nhà trọ trước khi quản lý nhân viên.'),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => context.go('/dashboard'),
                  child: const Text('Về trang tổng quan'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final membersAsync = ref.watch(propertyMembersProvider);
    final myRole = ref.watch(currentMemberRoleProvider).valueOrNull;
    final myUserId = ref.watch(currentUserProvider)?.id;
    final canManageMembers = myRole?.canManageMembers ?? false;

    return Scaffold(
      appBar: const WorkspaceAppBar(title: Text('Nhân viên')),
      floatingActionButton: canManageMembers
          ? FloatingActionButton.extended(
              onPressed: () => showDialog(
                context: context,
                builder: (_) => _InviteMemberDialog(propertyId: property.id),
              ),
              icon: const Icon(AppIcons.personAddAlt),
              label: const Text('Mời thành viên'),
            )
          : null,
      body: membersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(userErrorMessage(error)),
          ),
        ),
        data: (members) {
          if (members.isEmpty) {
            return EmptyState(
              icon: AppIcons.group,
              title: 'Chưa có thành viên nào',
              message: canManageMembers
                  ? 'Bấm "Mời thành viên" để thêm người quản lý hoặc nhân '
                      'viên — họ cần đã tự đăng ký tài khoản trước.'
                  : 'Chủ nhà trọ chưa thêm thành viên nào khác.',
              actionLabel: canManageMembers ? 'Mời thành viên' : null,
              onAction: canManageMembers
                  ? () => showDialog(
                        context: context,
                        builder: (_) =>
                            _InviteMemberDialog(propertyId: property.id),
                      )
                  : null,
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: members.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final member = members[index];
              final isSelf = member.userId == myUserId;

              return Card(
                child: ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: CircleAvatar(
                    backgroundColor:
                        context.colors.primary.withValues(alpha: 0.12),
                    child: Text(
                      member.displayName.isNotEmpty
                          ? member.displayName[0].toUpperCase()
                          : '?',
                      style: TextStyle(
                          color: context.colors.primary,
                          fontWeight: FontWeight.bold),
                    ),
                  ),
                  title: Row(
                    children: [
                      Flexible(
                          child: Text(member.displayName,
                              overflow: TextOverflow.ellipsis)),
                      if (isSelf) ...[
                        const SizedBox(width: 6),
                        const StatusChip(
                            label: 'Bạn',
                            color: AppSemanticColor.info,
                            dense: true),
                      ],
                    ],
                  ),
                  subtitle: Text(
                    [
                      member.email,
                      if (member.phone != null && member.phone!.isNotEmpty)
                        member.phone
                    ].join(' • '),
                  ),
                  trailing: canManageMembers
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            DropdownButton<MemberRole>(
                              value: member.role,
                              underline: const SizedBox.shrink(),
                              items: MemberRole.values
                                  .map((r) => DropdownMenuItem(
                                      value: r, child: Text(r.label)))
                                  .toList(),
                              onChanged: isSelf
                                  ? null
                                  : (role) {
                                      if (role != null) {
                                        _changeRole(context, ref, property.id,
                                            member, role);
                                      }
                                    },
                            ),
                            IconButton(
                              icon: const Icon(AppIcons.personRemove),
                              tooltip: isSelf
                                  ? 'Không thể tự gỡ chính mình'
                                  : 'Gỡ khỏi nhà trọ',
                              onPressed: isSelf
                                  ? null
                                  : () => _confirmRemove(
                                      context, ref, property.id, member),
                            ),
                          ],
                        )
                      : StatusChip(
                          label: member.role.label,
                          color: _roleColor(member.role)),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _changeRole(
    BuildContext context,
    WidgetRef ref,
    String propertyId,
    PropertyMember member,
    MemberRole role,
  ) async {
    try {
      await ref.read(memberRepositoryProvider).updateRole(
            propertyId: propertyId,
            userId: member.userId,
            role: role,
          );
      ref.invalidate(propertyMembersProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  'Đã đổi vai trò của ${member.displayName} thành ${role.label}.')),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(translateDbError(error))));
      }
    }
  }

  Future<void> _confirmRemove(
    BuildContext context,
    WidgetRef ref,
    String propertyId,
    PropertyMember member,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Gỡ thành viên?'),
        content: Text(
          'Gỡ "${member.displayName}" khỏi nhà trọ? Người này sẽ không còn '
          'xem/thao tác được bất kỳ dữ liệu nào của nhà trọ nữa.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style:
                FilledButton.styleFrom(backgroundColor: context.colors.danger),
            child: const Text('Gỡ'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await ref.read(memberRepositoryProvider).removeMember(
            propertyId: propertyId,
            userId: member.userId,
          );
      ref.invalidate(propertyMembersProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Đã gỡ thành viên.')));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(translateDbError(error))));
      }
    }
  }
}

class _InviteMemberDialog extends ConsumerStatefulWidget {
  const _InviteMemberDialog({required this.propertyId});

  final String propertyId;

  @override
  ConsumerState<_InviteMemberDialog> createState() =>
      _InviteMemberDialogState();
}

class _InviteMemberDialogState extends ConsumerState<_InviteMemberDialog> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  MemberRole _role = MemberRole.staff;
  bool _submitting = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);
    try {
      await ref.read(memberRepositoryProvider).inviteMember(
            propertyId: widget.propertyId,
            email: _emailCtrl.text,
            role: _role,
          );
      ref.invalidate(propertyMembersProvider);
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Đã thêm ${_emailCtrl.text.trim()} vào nhà trọ.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is MemberValidationException
                  ? userErrorMessage(error)
                  : translateDbError(error),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Mời thành viên'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Người được mời cần đã tự đăng ký tài khoản trước (trang '
                'Đăng ký) — nhập đúng email họ dùng để đăng ký.',
                style: TextStyle(
                    color: context.colors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _emailCtrl,
                decoration: const InputDecoration(
                  labelText: 'Email *',
                  hintText: 'vidu@email.com',
                ),
                keyboardType: TextInputType.emailAddress,
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Bắt buộc' : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<MemberRole>(
                initialValue: _role,
                decoration: const InputDecoration(labelText: 'Vai trò'),
                items: MemberRole.values
                    .where((r) => r != MemberRole.owner)
                    .map(
                        (r) => DropdownMenuItem(value: r, child: Text(r.label)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _role = v);
                },
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _role == MemberRole.manager
                      ? 'Quản lý: xem + sửa/xóa mọi dữ liệu (phòng, hợp đồng, hóa đơn, chi phí...).'
                      : 'Nhân viên: xem mọi dữ liệu, ghi chỉ số điện nước + thu tiền; '
                          'không sửa/xóa được phòng, hợp đồng, giá, hóa đơn, chi phí.',
                  style: TextStyle(
                      color: context.colors.textSecondary, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Mời'),
        ),
      ],
    );
  }
}
