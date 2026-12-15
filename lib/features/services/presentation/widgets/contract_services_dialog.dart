import 'package:quan_li_nha_tro/core/theme/app_theme.dart';
import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../../core/utils/user_error.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/db_error_translator.dart';
import '../../../tenants/domain/contract.dart';
import '../../application/service_providers.dart';
import '../../data/service_repository.dart';
import '../../domain/contract_service.dart';
import '../../domain/property_service.dart';

/// Hộp thoại gán/bỏ dịch vụ (wifi, gửi xe...) cho MỘT hợp đồng cụ thể,
/// mở từ nút "Dịch vụ" trên tab Hợp đồng (`tenants_page.dart`).
///
/// Dịch vụ phải có sẵn trong danh mục (trang "Dịch vụ",
/// `services_page.dart`) trước khi gán được ở đây — nếu danh mục trống
/// hoặc không còn dịch vụ nào đang hoạt động, hộp thoại hướng người
/// dùng sang đó trước.
class ContractServicesDialog extends ConsumerStatefulWidget {
  const ContractServicesDialog({required this.contract, super.key});

  final ContractView contract;

  @override
  ConsumerState<ContractServicesDialog> createState() =>
      _ContractServicesDialogState();
}

class _ContractServicesDialogState
    extends ConsumerState<ContractServicesDialog> {
  String? _selectedServiceId;
  final _quantityCtrl = TextEditingController(text: '1');
  bool _busy = false;

  @override
  void dispose() {
    _quantityCtrl.dispose();
    super.dispose();
  }

  void _invalidate() {
    ref.invalidate(contractServicesProvider(widget.contract.id));
  }

  Future<void> _assign() async {
    final serviceId = _selectedServiceId;
    if (serviceId == null) return;
    final quantity = int.tryParse(_quantityCtrl.text.trim());
    if (quantity == null || quantity < 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Số lượng phải từ 1 trở lên.')),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(serviceRepositoryProvider).assignService(
            contractId: widget.contract.id,
            serviceId: serviceId,
            quantity: quantity,
          );
      _invalidate();
      setState(() {
        _selectedServiceId = null;
        _quantityCtrl.text = '1';
      });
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
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editQuantity(ContractServiceView current) async {
    final ctrl = TextEditingController(text: current.quantity.toString());
    final newQuantity = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Sửa số lượng — ${current.serviceName}'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Số lượng (${current.billingType.unitLabel})',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () {
              final value = int.tryParse(ctrl.text.trim());
              Navigator.pop(context, value);
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newQuantity == null || newQuantity < 1 || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref.read(serviceRepositoryProvider).assignService(
            contractId: widget.contract.id,
            serviceId: current.serviceId,
            quantity: newQuantity,
          );
      _invalidate();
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
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(ContractServiceView service) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bỏ dịch vụ?'),
        content: Text(
          'Bỏ "${service.serviceName}" khỏi hợp đồng này? '
          'Hóa đơn kỳ tới sẽ không còn tính dịch vụ này nữa.',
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
            child: const Text('Bỏ dịch vụ'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _busy = true);
    try {
      await ref.read(serviceRepositoryProvider).removeService(
            contractId: widget.contract.id,
            serviceId: service.serviceId,
          );
      _invalidate();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(translateDbError(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final assignedAsync = ref.watch(
      contractServicesProvider(widget.contract.id),
    );
    final activeServices = ref.watch(activePropertyServicesProvider);

    return AlertDialog(
      title: Text('Dịch vụ — Phòng ${widget.contract.roomCode}'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            assignedAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (error, _) => Text(userErrorMessage(error)),
              data: (assigned) {
                if (assigned.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Hợp đồng chưa gán dịch vụ nào.'),
                  );
                }
                return Column(
                  children: assigned.map((service) {
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(service.serviceName),
                        subtitle: Text(
                          '${service.quantity} ${service.billingType.unitLabel} × '
                          '${formatCurrency(service.unitPrice)} = '
                          '${formatCurrency(service.amount)}'
                          '${service.isActive ? '' : '  •  Dịch vụ đã ngừng, sẽ không tính vào hóa đơn kỳ tới'}',
                          style: service.isActive
                              ? null
                              : TextStyle(color: context.colors.warning),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(AppIcons.edit),
                              tooltip: 'Sửa số lượng',
                              onPressed:
                                  _busy ? null : () => _editQuantity(service),
                            ),
                            IconButton(
                              icon: const Icon(AppIcons.delete),
                              tooltip: 'Bỏ dịch vụ',
                              onPressed: _busy ? null : () => _remove(service),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
            const Divider(height: 24),
            if (activeServices.isEmpty)
              const Text(
                'Nhà trọ chưa có dịch vụ nào đang hoạt động trong danh mục. '
                'Vào trang "Dịch vụ" ở menu bên trái để thêm trước.',
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: DropdownButtonFormField<String>(
                      initialValue: _selectedServiceId,
                      decoration: const InputDecoration(
                        labelText: 'Thêm dịch vụ',
                      ),
                      items: activeServices
                          .map(
                            (s) => DropdownMenuItem(
                              value: s.id,
                              child: Text(
                                '${s.name} (${formatCurrency(s.unitPrice)}/${s.billingType.unitLabel})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: _busy
                          ? null
                          : (v) {
                              setState(() {
                                _selectedServiceId = v;
                                final service = activeServices.firstWhere(
                                  (s) => s.id == v,
                                  orElse: () => activeServices.first,
                                );
                                _quantityCtrl.text = service.billingType ==
                                        ServiceBillingType.perPerson
                                    ? (widget.contract.tenants.isEmpty
                                        ? '1'
                                        : widget.contract.tenants.length
                                            .toString())
                                    : '1';
                              });
                            },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 1,
                    child: TextField(
                      controller: _quantityCtrl,
                      enabled: !_busy,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Số lượng',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    icon: const Icon(AppIcons.add),
                    tooltip: 'Gán dịch vụ',
                    onPressed:
                        _busy || _selectedServiceId == null ? null : _assign,
                  ),
                ],
              ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
      ],
    );
  }
}
