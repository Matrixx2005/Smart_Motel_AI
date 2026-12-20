import '../../../core/utils/money_input.dart';
import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../core/utils/user_error.dart';
import '../../../shared/widgets/workspace_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/db_error_translator.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../members/application/member_providers.dart';
import '../../properties/application/property_providers.dart';
import '../application/service_providers.dart';
import '../data/service_repository.dart';
import '../domain/property_service.dart';

/// Trang "Dịch vụ": quản lý danh mục dịch vụ khác của nhà trọ (wifi,
/// gửi xe, vệ sinh chung, thang máy...). Mỗi dịch vụ ở đây là một MỨC
/// GIÁ dùng chung cho cả nhà trọ — việc gán dịch vụ nào cho hợp đồng
/// nào (và số lượng cụ thể) làm ở nút "Dịch vụ" trên từng hợp đồng,
/// tab Hợp đồng (xem `ContractServicesDialog`).
class ServicesPage extends ConsumerWidget {
  const ServicesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final property = ref.watch(currentPropertyProvider);

    if (property == null) {
      return Scaffold(
        appBar: const WorkspaceAppBar(title: Text('Dịch vụ')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Bạn cần tạo nhà trọ trước khi quản lý dịch vụ.'),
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

    final servicesAsync = ref.watch(propertyServicesProvider);
    final canManage = ref.watch(canManageProvider);

    return Scaffold(
      appBar: const WorkspaceAppBar(title: Text('Dịch vụ')),
      floatingActionButton: canManage
          ? FloatingActionButton.extended(
              onPressed: () => showDialog(
                context: context,
                builder: (_) => const _ServiceFormDialog(),
              ),
              icon: const Icon(AppIcons.add),
              label: const Text('Thêm dịch vụ'),
            )
          : null,
      body: servicesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(userErrorMessage(error)),
          ),
        ),
        data: (services) {
          if (services.isEmpty) {
            return EmptyState(
              icon: AppIcons.roomService,
              title: 'Chưa có dịch vụ nào',
              message: canManage
                  ? 'Bấm "Thêm dịch vụ" để thêm wifi, gửi xe, vệ sinh chung... '
                      'Sau khi thêm, vào tab Hợp đồng để gán dịch vụ cho từng hợp đồng cụ thể.'
                  : 'Chủ nhà trọ chưa thêm dịch vụ nào.',
              actionLabel: canManage ? 'Thêm dịch vụ' : null,
              onAction: canManage
                  ? () => showDialog(
                        context: context,
                        builder: (_) => const _ServiceFormDialog(),
                      )
                  : null,
            );
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('Tên dịch vụ')),
                  DataColumn(label: Text('Đơn giá')),
                  DataColumn(label: Text('Cách tính')),
                  DataColumn(label: Text('Trạng thái')),
                  DataColumn(label: Text('')),
                ],
                rows: services.map((service) {
                  return DataRow(
                    cells: [
                      DataCell(Text(service.name)),
                      DataCell(
                        Text(
                          '${formatCurrency(service.unitPrice)} / ${service.billingType.unitLabel}',
                        ),
                      ),
                      DataCell(Text(service.billingType.label)),
                      DataCell(
                        StatusChip(
                          label:
                              service.isActive ? 'Đang cung cấp' : 'Đã ngừng',
                          color: service.isActive
                              ? AppSemanticColor.success
                              : AppSemanticColor.neutral,
                        ),
                      ),
                      DataCell(
                        canManage
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(AppIcons.edit),
                                    tooltip: 'Sửa',
                                    onPressed: () => showDialog(
                                      context: context,
                                      builder: (_) =>
                                          _ServiceFormDialog(service: service),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(AppIcons.delete),
                                    tooltip: 'Xóa',
                                    onPressed: () =>
                                        _confirmDelete(context, ref, service),
                                  ),
                                ],
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    PropertyService service,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa dịch vụ?'),
        content: Text(
          'Xóa dịch vụ "${service.name}" khỏi danh mục? '
          'Nếu dịch vụ này đang được gán cho hợp đồng nào, bạn sẽ được '
          'đề nghị chuyển sang "Ngừng cung cấp" thay vì xóa.',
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
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await ref.read(serviceRepositoryProvider).deleteService(service.id);
      ref.invalidate(propertyServicesProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Đã xóa dịch vụ.')));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is ServiceValidationException
                  ? userErrorMessage(error)
                  : translateDbError(error),
            ),
          ),
        );
      }
    }
  }
}

class _ServiceFormDialog extends ConsumerStatefulWidget {
  const _ServiceFormDialog({this.service});

  final PropertyService? service;

  @override
  ConsumerState<_ServiceFormDialog> createState() => _ServiceFormDialogState();
}

class _ServiceFormDialogState extends ConsumerState<_ServiceFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _unitPriceCtrl;
  late ServiceBillingType _billingType;
  late bool _isActive;
  bool _submitting = false;

  bool get _isEdit => widget.service != null;

  @override
  void initState() {
    super.initState();
    final s = widget.service;
    _nameCtrl = TextEditingController(text: s?.name ?? '');
    _unitPriceCtrl = TextEditingController(
      text: formatMoneyInput(s?.unitPrice),
    );
    _billingType = s?.billingType ?? ServiceBillingType.perRoom;
    _isActive = s?.isActive ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _unitPriceCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);
    try {
      final repo = ref.read(serviceRepositoryProvider);
      final unitPrice = parseMoney(_unitPriceCtrl.text)!;
      if (_isEdit) {
        await repo.updateService(
          serviceId: widget.service!.id,
          name: _nameCtrl.text.trim(),
          unitPrice: unitPrice,
          billingType: _billingType,
          isActive: _isActive,
        );
      } else {
        final property = ref.read(currentPropertyProvider);
        if (property == null) return;
        await repo.createService(
          propertyId: property.id,
          name: _nameCtrl.text.trim(),
          unitPrice: unitPrice,
          billingType: _billingType,
        );
      }
      ref.invalidate(propertyServicesProvider);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is ServiceValidationException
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
      title: Text(_isEdit ? 'Sửa dịch vụ' : 'Thêm dịch vụ'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Tên dịch vụ *',
                  hintText: 'Ví dụ: Wifi, Gửi xe, Vệ sinh chung',
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Bắt buộc' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _unitPriceCtrl,
                inputFormatters: const [MoneyInputFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Đơn giá (đ) *',
                ),
                keyboardType: TextInputType.number,
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return 'Bắt buộc';
                  final amount = parseMoney(v);
                  if (amount == null || amount < 0) {
                    return 'Nhập số tiền từ 0 trở lên.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<ServiceBillingType>(
                initialValue: _billingType,
                decoration: const InputDecoration(labelText: 'Cách tính'),
                items: ServiceBillingType.values
                    .map(
                      (t) => DropdownMenuItem(
                        value: t,
                        child: Text('${t.label} (đơn vị: ${t.unitLabel})'),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _billingType = v);
                },
              ),
              if (_isEdit) ...[
                const SizedBox(height: 4),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Đang cung cấp'),
                  subtitle: const Text(
                    'Tắt nếu nhà trọ ngừng cung cấp dịch vụ này — hóa đơn kỳ '
                    'tới sẽ không tính dịch vụ này nữa, nhưng hợp đồng vẫn '
                    'giữ lịch sử đã gán.',
                  ),
                  value: _isActive,
                  onChanged: (v) => setState(() => _isActive = v),
                ),
              ],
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
              : Text(_isEdit ? 'Lưu' : 'Thêm'),
        ),
      ],
    );
  }
}
