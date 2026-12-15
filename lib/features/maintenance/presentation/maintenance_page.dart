import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../core/utils/user_error.dart';
import '../../../shared/widgets/workspace_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/db_error_translator.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../members/application/member_providers.dart';
import '../../properties/application/property_providers.dart';
import '../../rooms/application/room_providers.dart';
import '../../rooms/domain/room.dart';
import '../application/maintenance_providers.dart';
import '../data/maintenance_repository.dart';
import '../domain/maintenance_task.dart';

final _dateFormat = DateFormat('dd/MM/yyyy');

AppSemanticColor _statusColor(MaintenanceTask task, DateTime today) {
  if (task.status == MaintenanceStatus.completed) {
    return AppSemanticColor.success;
  }
  if (task.status == MaintenanceStatus.skipped) return AppSemanticColor.neutral;
  if (task.isOverdue(today)) return AppSemanticColor.danger;
  if (task.isDueSoon(today)) return AppSemanticColor.warning;
  return AppSemanticColor.info;
}

String _statusLabel(MaintenanceTask task, DateTime today) {
  if (task.status != MaintenanceStatus.pending) return task.status.label;
  if (task.isOverdue(today)) return 'Quá hạn';
  if (task.isDueSoon(today)) return 'Sắp đến hạn';
  return 'Chưa đến hạn';
}

/// Trang "Bảo trì": nhắc nhở các việc bảo trì/kiểm tra định kỳ (bình
/// nóng lạnh, máy lạnh, PCCC...) cho từng phòng hoặc cả nhà trọ. Mọi
/// thành viên xem được; chỉ `owner`/`manager` thêm/sửa/xóa/đánh dấu
/// hoàn thành — xem `canManageProvider`.
class MaintenancePage extends ConsumerWidget {
  const MaintenancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final property = ref.watch(currentPropertyProvider);

    if (property == null) {
      return Scaffold(
        appBar: const WorkspaceAppBar(title: Text('Bảo trì')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Bạn cần tạo nhà trọ trước khi lên lịch bảo trì.'),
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

    final tasksAsync = ref.watch(maintenanceTasksProvider);
    final canManage = ref.watch(canManageProvider);
    final today = DateTime.now();

    return Scaffold(
      appBar: const WorkspaceAppBar(title: Text('Bảo trì')),
      floatingActionButton: canManage
          ? FloatingActionButton.extended(
              onPressed: () => showDialog(
                context: context,
                builder: (_) => _TaskFormDialog(propertyId: property.id),
              ),
              icon: const Icon(AppIcons.add),
              label: const Text('Thêm việc bảo trì'),
            )
          : null,
      body: tasksAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(userErrorMessage(error)),
          ),
        ),
        data: (tasks) {
          if (tasks.isEmpty) {
            return EmptyState(
              icon: AppIcons.build,
              title: 'Chưa có việc bảo trì nào',
              message: canManage
                  ? 'Bấm "Thêm việc bảo trì" để lên lịch kiểm tra/bảo trì định kỳ '
                      '(máy lạnh, bình nóng lạnh, PCCC...) cho từng phòng hoặc cả nhà trọ.'
                  : 'Chủ nhà trọ chưa lên lịch bảo trì nào.',
              actionLabel: canManage ? 'Thêm việc bảo trì' : null,
              onAction: canManage
                  ? () => showDialog(
                        context: context,
                        builder: (_) =>
                            _TaskFormDialog(propertyId: property.id),
                      )
                  : null,
            );
          }

          final pending = tasks
              .where((t) => t.status == MaintenanceStatus.pending)
              .toList();
          final done = tasks
              .where((t) => t.status != MaintenanceStatus.pending)
              .toList();
          final ordered = [...pending, ...done];

          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
            itemCount: ordered.length,
            itemBuilder: (context, index) => _TaskCard(
              task: ordered[index],
              today: today,
              canManage: canManage,
              propertyId: property.id,
            ),
          );
        },
      ),
    );
  }
}

class _TaskCard extends ConsumerWidget {
  const _TaskCard({
    required this.task,
    required this.today,
    required this.canManage,
    required this.propertyId,
  });

  final MaintenanceTask task;
  final DateTime today;
  final bool canManage;
  final String propertyId;

  Future<void> _markStatus(
      BuildContext context, WidgetRef ref, MaintenanceStatus status) async {
    try {
      await ref
          .read(maintenanceRepositoryProvider)
          .markTaskStatus(task: task, status: status);
      ref.invalidate(maintenanceTasksProvider);
      if (context.mounted) {
        final message = status == MaintenanceStatus.completed
            ? (task.isRecurring
                ? 'Đã hoàn thành — đã tạo nhắc nhở kế tiếp sau ${task.recurrenceDays} ngày.'
                : 'Đã hoàn thành.')
            : 'Đã bỏ qua.';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(translateDbError(error))));
      }
    }
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa việc bảo trì?'),
        content: Text('Xóa "${task.title}"? Không thể hoàn tác.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Hủy')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style:
                FilledButton.styleFrom(backgroundColor: context.colors.danger),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await ref.read(maintenanceRepositoryProvider).deleteTask(task.id);
      ref.invalidate(maintenanceTasksProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Đã xóa việc bảo trì.')));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(translateDbError(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPending = task.status == MaintenanceStatus.pending;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(task.title,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold)),
                StatusChip(
                    label: _statusLabel(task, today),
                    color: _statusColor(task, today)),
                StatusChip(
                  label: task.roomCode != null
                      ? 'Phòng ${task.roomCode}'
                      : 'Cả nhà trọ',
                  color: AppSemanticColor.neutral,
                ),
                if (task.isRecurring)
                  StatusChip(
                    label: 'Lặp lại mỗi ${task.recurrenceDays} ngày',
                    color: AppSemanticColor.info,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text('Hạn: ${_dateFormat.format(task.nextDueDate)}'),
            if (task.lastCompletedAt != null)
              Text(
                  'Lần cuối hoàn thành: ${_dateFormat.format(task.lastCompletedAt!)}',
                  style: TextStyle(
                      color: context.colors.textSecondary, fontSize: 13)),
            if (task.notes != null && task.notes!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(task.notes!,
                  style: TextStyle(color: context.colors.textSecondary)),
            ],
            if (canManage) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (isPending) ...[
                      OutlinedButton.icon(
                        onPressed: () => _markStatus(
                            context, ref, MaintenanceStatus.skipped),
                        icon: const Icon(AppIcons.skipNext),
                        label: const Text('Bỏ qua'),
                      ),
                      FilledButton.icon(
                        onPressed: () => _markStatus(
                            context, ref, MaintenanceStatus.completed),
                        icon: const Icon(AppIcons.checkCircle),
                        label: const Text('Hoàn thành'),
                      ),
                    ],
                    IconButton(
                      icon: const Icon(AppIcons.edit),
                      tooltip: 'Sửa',
                      onPressed: () => showDialog(
                        context: context,
                        builder: (_) =>
                            _TaskFormDialog(propertyId: propertyId, task: task),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(AppIcons.delete),
                      tooltip: 'Xóa',
                      onPressed: () => _confirmDelete(context, ref),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TaskFormDialog extends ConsumerStatefulWidget {
  const _TaskFormDialog({required this.propertyId, this.task});

  final String propertyId;
  final MaintenanceTask? task;

  @override
  ConsumerState<_TaskFormDialog> createState() => _TaskFormDialogState();
}

class _TaskFormDialogState extends ConsumerState<_TaskFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleCtrl;
  late final TextEditingController _notesCtrl;
  late final TextEditingController _recurrenceCtrl;
  String? _roomId;
  late DateTime _dueDate;
  bool _submitting = false;

  bool get _isEdit => widget.task != null;

  @override
  void initState() {
    super.initState();
    final t = widget.task;
    _titleCtrl = TextEditingController(text: t?.title ?? '');
    _notesCtrl = TextEditingController(text: t?.notes ?? '');
    _recurrenceCtrl =
        TextEditingController(text: t?.recurrenceDays?.toString() ?? '');
    _roomId = t?.roomId;
    _dueDate = t?.nextDueDate ?? DateTime.now();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _notesCtrl.dispose();
    _recurrenceCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueDate,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (picked != null) setState(() => _dueDate = picked);
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);
    final recurrence = _recurrenceCtrl.text.trim().isEmpty
        ? null
        : int.tryParse(_recurrenceCtrl.text.trim());
    try {
      final repo = ref.read(maintenanceRepositoryProvider);
      if (_isEdit) {
        await repo.updateTask(
          taskId: widget.task!.id,
          title: _titleCtrl.text,
          nextDueDate: _dueDate,
          roomId: _roomId,
          notes: _notesCtrl.text,
          recurrenceDays: recurrence,
        );
      } else {
        await repo.createTask(
          propertyId: widget.propertyId,
          title: _titleCtrl.text,
          nextDueDate: _dueDate,
          roomId: _roomId,
          notes: _notesCtrl.text,
          recurrenceDays: recurrence,
        );
      }
      ref.invalidate(maintenanceTasksProvider);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is MaintenanceValidationException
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
    final roomsAsync = ref.watch(roomsProvider);

    return AlertDialog(
      title: Text(_isEdit ? 'Sửa việc bảo trì' : 'Thêm việc bảo trì'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên việc *',
                    hintText: 'Ví dụ: Bảo trì máy lạnh, Kiểm tra PCCC',
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Bắt buộc' : null,
                ),
                const SizedBox(height: 12),
                roomsAsync.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (e, _) => Text(userErrorMessage(e)),
                  data: (rooms) => DropdownButtonFormField<String?>(
                    initialValue: _roomId,
                    decoration: const InputDecoration(labelText: 'Áp dụng cho'),
                    items: [
                      const DropdownMenuItem(
                          value: null, child: Text('Cả nhà trọ')),
                      for (final Room r in rooms)
                        DropdownMenuItem(
                            value: r.id, child: Text('Phòng ${r.code}')),
                    ],
                    onChanged: (v) => setState(() => _roomId = v),
                  ),
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: _pickDate,
                  child: InputDecorator(
                    decoration:
                        const InputDecoration(labelText: 'Hạn thực hiện'),
                    child: Row(
                      children: [
                        Expanded(child: Text(_dateFormat.format(_dueDate))),
                        const Icon(AppIcons.calendarToday, size: 18),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _recurrenceCtrl,
                  decoration: const InputDecoration(
                    labelText:
                        'Lặp lại mỗi (số ngày, để trống nếu chỉ làm 1 lần)',
                  ),
                  keyboardType: TextInputType.number,
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return null;
                    final n = int.tryParse(v.trim());
                    if (n == null || n <= 0) return 'Nhập số ngày lớn hơn 0.';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _notesCtrl,
                  decoration: const InputDecoration(labelText: 'Ghi chú'),
                  maxLines: 2,
                ),
              ],
            ),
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
                  child: CircularProgressIndicator(strokeWidth: 2))
              : Text(_isEdit ? 'Lưu' : 'Thêm'),
        ),
      ],
    );
  }
}
