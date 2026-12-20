import '../../../../core/utils/money_input.dart';
import 'package:quan_li_nha_tro/core/theme/app_theme.dart';
import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../../core/utils/user_error.dart';
import '../../../../core/utils/operation_identity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/db_error_translator.dart';
import '../../../payments/application/payment_providers.dart';
import '../../../payments/data/payment_repository.dart';
import '../../../payments/domain/payment.dart';
import '../../application/contract_providers.dart';
import '../../domain/contract.dart';

final _dateFormat = DateFormat('dd/MM/yyyy');

/// Hộp thoại quản lý tiền cọc của MỘT hợp đồng — ghi nhận thu cọc,
/// hoàn cọc (một phần hoặc toàn bộ), xem lịch sử. Mở từ nút "Tiền cọc"
/// trên mỗi hợp đồng ở tab Hợp đồng (`tenants_page.dart`).
///
/// `deposit_status` hiển thị ở đây lấy từ [contract] (snapshot lúc mở
/// dialog) — do trạng thái này do trigger Postgres
/// (`recalc_deposit_status_after_payment`,
/// `database/deposit_refund_sync.sql`) tự tính lại sau khi hoàn cọc,
/// không tính tay ở Flutter, nên chip trạng thái chỉ chắc chắn đúng
/// sau khi đóng và mở lại dialog (lúc đó `contractsProvider` đã được
/// tải lại) — lịch sử thu/hoàn bên dưới thì luôn cập nhật ngay.
class DepositDialog extends ConsumerWidget {
  const DepositDialog({required this.contract, super.key});

  final ContractView contract;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final paymentsAsync = ref.watch(depositPaymentsProvider(contract.id));

    return AlertDialog(
      title: Text('Tiền cọc — Phòng ${contract.roomCode}'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _DepositSummary(
              contract: contract,
              payments: paymentsAsync.valueOrNull ?? const [],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () =>
                      _openEntryDialog(context, ref, isRefund: false),
                  icon: const Icon(AppIcons.add),
                  label: const Text('Ghi nhận thu cọc'),
                ),
                OutlinedButton.icon(
                  onPressed: () =>
                      _openEntryDialog(context, ref, isRefund: true),
                  icon: const Icon(AppIcons.undo),
                  label: const Text('Hoàn cọc'),
                ),
              ],
            ),
            const Divider(height: 24),
            Text('Lịch sử', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            paymentsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (error, _) => Text(userErrorMessage(error)),
              data: (payments) {
                if (payments.isEmpty) {
                  return const Text('Chưa có khoản thu/hoàn cọc nào.');
                }
                return Column(
                  children: payments.map((p) {
                    final isRefund = p.kind == PaymentKind.depositRefund;
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        isRefund
                            ? AppIcons.arrowUpward
                            : AppIcons.arrowDownward,
                        color: isRefund
                            ? context.colors.warning
                            : context.colors.success,
                      ),
                      title: Text(
                        '${isRefund ? 'Hoàn' : 'Thu'} ${formatCurrency(p.amount)} • ${p.method.label}',
                      ),
                      subtitle: Text(
                        '${_dateFormat.format(p.paidAt.toLocal())}'
                        '${p.reference != null && p.reference!.isNotEmpty ? ' • ${p.reference}' : ''}',
                      ),
                    );
                  }).toList(),
                );
              },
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

  Future<void> _openEntryDialog(
    BuildContext context,
    WidgetRef ref, {
    required bool isRefund,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _DepositEntryDialog(contract: contract, isRefund: isRefund),
    );
    if (saved == true) {
      ref.invalidate(depositPaymentsProvider(contract.id));
      ref.invalidate(contractsProvider);
    }
  }
}

class _DepositSummary extends StatelessWidget {
  const _DepositSummary({required this.contract, required this.payments});

  final ContractView contract;
  final List<Payment> payments;

  @override
  Widget build(BuildContext context) {
    final refunded = payments
        .where((p) => p.kind == PaymentKind.depositRefund)
        .fold<int>(0, (sum, p) => sum + p.amount);
    final remaining = contract.depositAmount - refunded;

    final Color color = switch (contract.depositStatus) {
      DepositStatus.held => context.colors.info,
      DepositStatus.partiallyRefunded => context.colors.warning,
      DepositStatus.refunded => context.colors.success,
    };

    return Card(
      color: color.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Chip(
              label: Text(contract.depositStatus.label),
              backgroundColor: color.withValues(alpha: 0.15),
              labelStyle: TextStyle(color: color),
              visualDensity: VisualDensity.compact,
            ),
            const SizedBox(height: 8),
            Text(
              'Tiền cọc theo hợp đồng: ${formatCurrency(contract.depositAmount)}',
            ),
            Text('Đã hoàn: ${formatCurrency(refunded)}'),
            Text(
              'Còn giữ: ${formatCurrency(remaining < 0 ? 0 : remaining)}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }
}

class _DepositEntryDialog extends ConsumerStatefulWidget {
  const _DepositEntryDialog({required this.contract, required this.isRefund});

  final ContractView contract;
  final bool isRefund;

  @override
  ConsumerState<_DepositEntryDialog> createState() =>
      _DepositEntryDialogState();
}

class _DepositEntryDialogState extends ConsumerState<_DepositEntryDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountCtrl;
  final _referenceCtrl = TextEditingController();
  PaymentMethod _method = PaymentMethod.cash;
  DateTime _paidAt = DateTime.now();
  bool _saving = false;
  final _operation = OperationIdentity();
  String? _error;

  @override
  void initState() {
    super.initState();
    _amountCtrl = TextEditingController(
      text: formatMoneyInput(widget.contract.depositAmount),
    );
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _referenceCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final repo = ref.read(paymentRepositoryProvider);
      final amount = parseMoney(_amountCtrl.text)!;
      final reference = _referenceCtrl.text.trim().isEmpty
          ? null
          : _referenceCtrl.text.trim();
      if (widget.isRefund) {
        await repo.recordDepositRefund(
          requestId: _operation.forPayload([
            widget.contract.id,
            widget.isRefund,
            amount,
            _method.dbValue,
            _paidAt.toUtc().toIso8601String(),
            _referenceCtrl.text.trim()
          ]),
          contractId: widget.contract.id,
          amount: amount,
          method: _method,
          paidAt: _paidAt,
          reference: reference,
        );
      } else {
        await repo.recordDepositCollected(
          requestId: _operation.forPayload([
            widget.contract.id,
            widget.isRefund,
            amount,
            _method.dbValue,
            _paidAt.toUtc().toIso8601String(),
            _referenceCtrl.text.trim()
          ]),
          contractId: widget.contract.id,
          amount: amount,
          method: _method,
          paidAt: _paidAt,
          reference: reference,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error = error is PaymentValidationException
            ? userErrorMessage(error)
            : translateDbError(error),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title:
            Text(widget.isRefund ? 'Hoàn tiền cọc' : 'Ghi nhận thu tiền cọc'),
        content: SizedBox(
          width: 420,
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFormField(
                    controller: _amountCtrl,
                    inputFormatters: const [MoneyInputFormatter()],
                    enabled: !_saving,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Số tiền (đ) *',
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return 'Bắt buộc';
                      final amount = parseMoney(v);
                      if (amount == null || amount <= 0) {
                        return 'Nhập số tiền lớn hơn 0.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<PaymentMethod>(
                    initialValue: _method,
                    decoration: const InputDecoration(labelText: 'Hình thức'),
                    items: PaymentMethod.values
                        .map(
                          (m) =>
                              DropdownMenuItem(value: m, child: Text(m.label)),
                        )
                        .toList(),
                    onChanged: _saving
                        ? null
                        : (v) {
                            if (v != null) setState(() => _method = v);
                          },
                  ),
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: _saving
                        ? null
                        : () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: _paidAt,
                              firstDate: widget.contract.startDate,
                              lastDate: DateTime.now().add(
                                const Duration(days: 1),
                              ),
                            );
                            if (picked != null) {
                              setState(() => _paidAt = picked);
                            }
                          },
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Ngày',
                        border: OutlineInputBorder(),
                      ),
                      child: Text(_dateFormat.format(_paidAt)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _referenceCtrl,
                    enabled: !_saving,
                    decoration: const InputDecoration(
                      labelText: 'Ghi chú / mã giao dịch',
                    ),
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
                : Text(widget.isRefund ? 'Hoàn cọc' : 'Ghi nhận'),
          ),
        ],
      ),
    );
  }
}
