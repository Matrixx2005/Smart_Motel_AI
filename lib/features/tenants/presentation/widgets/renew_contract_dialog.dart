import '../../../../core/utils/money_input.dart';
import '../../../../core/utils/user_error.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/db_error_translator.dart';
import '../../application/contract_providers.dart';
import '../../domain/contract.dart';
import '../../domain/contract_expiry.dart';
import 'contract_date_field.dart';

class RenewContractDialog extends ConsumerStatefulWidget {
  const RenewContractDialog({super.key, required this.contract});
  final ContractView contract;

  @override
  ConsumerState<RenewContractDialog> createState() =>
      _RenewContractDialogState();
}

class _RenewContractDialogState extends ConsumerState<RenewContractDialog> {
  final _formKey = GlobalKey<FormState>();
  final _rentController = TextEditingController();
  DateTime? _endDate;
  bool _saving = false;
  String? _error;

  DateTime get _firstDate {
    final today = contractCalendarDay(DateTime.now());
    var first = DateTime(today.year, today.month, today.day + 1);
    final oldEnd = widget.contract.endDate;
    if (oldEnd != null && !oldEnd.isBefore(first)) {
      first = DateTime(oldEnd.year, oldEnd.month, oldEnd.day + 1);
    }
    if (widget.contract.startDate.isAfter(first)) {
      first = widget.contract.startDate;
    }
    return first;
  }

  @override
  void dispose() {
    _rentController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(contractRepositoryProvider).renewContract(
            contractId: widget.contract.id,
            endDate: _endDate!,
            monthlyRent: _rentController.text.trim().isEmpty
                ? null
                : parseMoney(_rentController.text)!,
          );
      ref.invalidate(contractsProvider);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error = error is ContractValidationException
            ? userErrorMessage(error)
            : translateDbError(error),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final contract = widget.contract;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text('Gia hạn hợp đồng phòng ${contract.roomCode}'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    contract.endDate == null
                        ? 'Hạn hiện tại: Không xác định thời hạn'
                        : 'Hạn hiện tại: ${DateFormat('dd/MM/yyyy').format(contract.endDate!)}',
                  ),
                  const SizedBox(height: 16),
                  ContractDateField(
                    label: 'Ngày hết hạn mới *',
                    value: _endDate,
                    firstDate: _firstDate,
                    enabled: !_saving,
                    onChanged: (value) => setState(() => _endDate = value),
                    validator: (value) => contractRenewalDateError(
                      endDate: value,
                      startDate: contract.startDate,
                      currentEndDate: contract.endDate,
                      today: DateTime.now(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _rentController,
                    inputFormatters: const [MoneyInputFormatter()],
                    enabled: !_saving,
                    keyboardType: TextInputType.number,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: 'Tiền thuê mới / tháng (đ, tùy chọn)',
                      helperText:
                          'Để trống để giữ ${formatCurrency(contract.monthlyRent)} / tháng.',
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) return null;
                      final rent = parseMoney(value);
                      return rent == null || rent < 0
                          ? 'Nhập số tiền từ 0 trở lên.'
                          : null;
                    },
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Tiền thuê mới áp dụng khi tạo hóa đơn tiếp theo. '
                    'Các hóa đơn đã tạo được giữ nguyên.',
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: _saving ? null : _submit,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Lưu gia hạn'),
          ),
        ],
      ),
    );
  }
}
