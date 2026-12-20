import '../../../core/utils/money_input.dart';
import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../core/utils/user_error.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/db_error_translator.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../members/application/member_providers.dart';
import '../../tenants/domain/contract.dart';
import '../application/contract_amendment_providers.dart';
import '../data/contract_amendment_repository.dart';
import '../domain/contract_amendment.dart';

final _dateFormat = DateFormat('dd/MM/yyyy');

/// Dialog "Phụ lục hợp đồng": lịch sử các lần thay đổi điều khoản của
/// MỘT hợp đồng (đổi giá thuê, đổi thời hạn, đổi người thuê, khác) —
/// chỉ `owner`/`manager` thêm/xóa được (xem `canManageProvider`), mọi
/// thành viên xem được để biết lịch sử.
class ContractAmendmentsDialog extends ConsumerWidget {
  const ContractAmendmentsDialog({super.key, required this.contract});

  final ContractView contract;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final amendmentsAsync = ref.watch(contractAmendmentsProvider(contract.id));
    final canManage = ref.watch(canManageProvider);

    return AlertDialog(
      title: Text('Phụ lục hợp đồng — phòng ${contract.roomCode}'),
      content: SizedBox(
        width: 500,
        height: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: amendmentsAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) =>
                    Center(child: Text(userErrorMessage(error))),
                data: (amendments) {
                  if (amendments.isEmpty) {
                    return EmptyState(
                      icon: AppIcons.historyEdu,
                      title: 'Chưa có phụ lục nào',
                      message: canManage
                          ? 'Bấm "Thêm phụ lục" để ghi lại lần thay đổi điều khoản đầu tiên.'
                          : 'Hợp đồng này chưa có lần thay đổi điều khoản nào.',
                    );
                  }
                  return ListView.separated(
                    itemCount: amendments.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final a = amendments[index];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(AppIcons.historyEdu),
                        title: Text(a.description),
                        subtitle: Text(
                          '${a.amendmentType.label} • Hiệu lực từ ${_dateFormat.format(a.effectiveDate)}'
                          '${a.oldMonthlyRent != null && a.newMonthlyRent != null ? ' • ${formatCurrency(a.oldMonthlyRent!)} → ${formatCurrency(a.newMonthlyRent!)}' : ''}',
                        ),
                        trailing: canManage
                            ? IconButton(
                                icon: const Icon(AppIcons.delete, size: 20),
                                tooltip: 'Xóa',
                                onPressed: () =>
                                    _confirmDelete(context, ref, a),
                              )
                            : null,
                      );
                    },
                  );
                },
              ),
            ),
            if (canManage) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => showDialog(
                    context: context,
                    builder: (_) => _AmendmentFormDialog(contract: contract),
                  ),
                  icon: const Icon(AppIcons.add),
                  label: const Text('Thêm phụ lục'),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('Đóng')),
      ],
    );
  }

  Future<void> _confirmDelete(
      BuildContext context, WidgetRef ref, ContractAmendment a) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa phụ lục?'),
        content: Text('Xóa phụ lục "${a.description}"? Không thể hoàn tác.'),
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
      await ref.read(contractAmendmentRepositoryProvider).deleteAmendment(a.id);
      ref.invalidate(contractAmendmentsProvider(a.contractId));
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Đã xóa phụ lục.')));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(translateDbError(error))));
      }
    }
  }
}

class _AmendmentFormDialog extends ConsumerStatefulWidget {
  const _AmendmentFormDialog({required this.contract});

  final ContractView contract;

  @override
  ConsumerState<_AmendmentFormDialog> createState() =>
      _AmendmentFormDialogState();
}

class _AmendmentFormDialogState extends ConsumerState<_AmendmentFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _descriptionCtrl;
  late final TextEditingController _newRentCtrl;
  AmendmentType _type = AmendmentType.rentChange;
  DateTime _effectiveDate = DateTime.now();
  DateTime? _newEndDate;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _descriptionCtrl = TextEditingController();
    _newRentCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _descriptionCtrl.dispose();
    _newRentCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate(
      DateTime initial, ValueChanged<DateTime> onPicked) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.now().subtract(const Duration(days: 365 * 3)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
    );
    if (picked != null) onPicked(picked);
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);
    final newRent =
        _newRentCtrl.text.trim().isEmpty ? null : parseMoney(_newRentCtrl.text);
    try {
      await ref.read(contractAmendmentRepositoryProvider).createAmendment(
            contractId: widget.contract.id,
            amendmentType: _type,
            effectiveDate: _effectiveDate,
            description: _descriptionCtrl.text,
            oldMonthlyRent: _type == AmendmentType.rentChange
                ? widget.contract.monthlyRent
                : null,
            newMonthlyRent: _type == AmendmentType.rentChange ? newRent : null,
            oldEndDate: _type == AmendmentType.termChange
                ? widget.contract.endDate
                : null,
            newEndDate: _type == AmendmentType.termChange ? _newEndDate : null,
          );
      ref.invalidate(contractAmendmentsProvider(widget.contract.id));
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is ContractAmendmentValidationException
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
      title: const Text('Thêm phụ lục'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<AmendmentType>(
                  initialValue: _type,
                  decoration: const InputDecoration(labelText: 'Loại thay đổi'),
                  items: AmendmentType.values
                      .map((t) =>
                          DropdownMenuItem(value: t, child: Text(t.label)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _type = v);
                  },
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () => _pickDate(_effectiveDate,
                      (d) => setState(() => _effectiveDate = d)),
                  child: InputDecorator(
                    decoration:
                        const InputDecoration(labelText: 'Ngày hiệu lực'),
                    child: Text(_dateFormat.format(_effectiveDate)),
                  ),
                ),
                if (_type == AmendmentType.rentChange) ...[
                  const SizedBox(height: 12),
                  Text(
                      'Giá thuê hiện tại: ${formatCurrency(widget.contract.monthlyRent)}',
                      style: TextStyle(
                          color: context.colors.textSecondary, fontSize: 13)),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _newRentCtrl,
                    inputFormatters: const [MoneyInputFormatter()],
                    decoration:
                        const InputDecoration(labelText: 'Giá thuê mới (đ) *'),
                    keyboardType: TextInputType.number,
                    validator: (v) {
                      if (_type != AmendmentType.rentChange) return null;
                      final n = parseMoney(v);
                      if (n == null || n < 0) return 'Nhập số tiền hợp lệ';
                      return null;
                    },
                  ),
                ],
                if (_type == AmendmentType.termChange) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Hạn hiện tại: ${widget.contract.endDate != null ? _dateFormat.format(widget.contract.endDate!) : 'Không xác định'}',
                    style: TextStyle(
                        color: context.colors.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: () => _pickDate(
                      _newEndDate ?? DateTime.now(),
                      (d) => setState(() => _newEndDate = d),
                    ),
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: 'Hạn mới'),
                      child: Text(_newEndDate != null
                          ? _dateFormat.format(_newEndDate!)
                          : 'Chọn ngày'),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _descriptionCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Mô tả *',
                    hintText: 'Ví dụ: Tăng giá thuê theo thỏa thuận hai bên',
                  ),
                  maxLines: 2,
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Bắt buộc' : null,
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
              : const Text('Thêm'),
        ),
      ],
    );
  }
}
