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
import '../../../shared/widgets/stat_card.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../members/application/member_providers.dart';
import '../../properties/application/property_providers.dart';
import '../application/expense_providers.dart';
import 'payment_settings_panel.dart';
import '../data/expense_repository.dart';
import '../domain/expense.dart';

String _periodLabel(DateTime period) => 'Tháng ${period.month}/${period.year}';

/// Màu chip theo danh mục — chỉ dùng để phân biệt trực quan trên bảng,
/// không mang ý nghĩa cảnh báo như `StatusChip` ở các trang khác.
AppSemanticColor _categoryColor(ExpenseCategory category) {
  switch (category) {
    case ExpenseCategory.electricityCommon:
    case ExpenseCategory.waterCommon:
    case ExpenseCategory.internet:
      return AppSemanticColor.info;
    case ExpenseCategory.repair:
    case ExpenseCategory.cleaning:
      return AppSemanticColor.warning;
    case ExpenseCategory.salary:
      return AppSemanticColor.success;
    case ExpenseCategory.tax:
      return AppSemanticColor.danger;
    case ExpenseCategory.other:
      return AppSemanticColor.neutral;
  }
}

/// Trang "Chi phí": ghi nhận các khoản chi của nhà trọ (điện/nước khu
/// chung, sửa chữa, lương, thuế...) theo từng tháng — chọn kỳ bằng
/// mũi tên qua lại, giống trang "Điện nước & Hóa đơn". Đây là phần
/// còn thiếu để trang Báo cáo tính được Lợi nhuận = Doanh thu - Chi
/// phí (trước đây chỉ có doanh thu từ `payments`).
class ExpensesPage extends ConsumerStatefulWidget {
  const ExpensesPage({super.key});

  @override
  ConsumerState<ExpensesPage> createState() => _ExpensesPageState();
}

class _ExpensesPageState extends ConsumerState<ExpensesPage> {
  bool _showPayment = false;

  late DateTime _period =
      DateTime(DateTime.now().year, DateTime.now().month, 1);

  void _changeMonth(int delta) {
    setState(() {
      _period = DateTime(_period.year, _period.month + delta, 1);
    });
  }

  void _invalidateAll() {
    ref.invalidate(expensesForMonthProvider(_period));
    ref.invalidate(monthlyExpenseTotalProvider);
    ref.invalidate(expenseSeriesProvider);
  }

  @override
  Widget build(BuildContext context) {
    final property = ref.watch(currentPropertyProvider);

    if (property == null) {
      return Scaffold(
        appBar: const WorkspaceAppBar(title: Text('Chi phí')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Bạn cần tạo nhà trọ trước khi ghi nhận chi phí.'),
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

    final expensesAsync = ref.watch(expensesForMonthProvider(_period));
    final canManage = ref.watch(canManageProvider);

    return Scaffold(
      appBar: const WorkspaceAppBar(title: Text('Chi phí')),
      floatingActionButton: canManage && !_showPayment
          ? FloatingActionButton.extended(
              onPressed: () => showDialog(
                context: context,
                builder: (_) => _ExpenseFormDialog(
                  propertyId: property.id,
                  initialDate: _period,
                  onSaved: _invalidateAll,
                ),
              ),
              icon: const Icon(AppIcons.add),
              label: const Text('Thêm chi phí'),
            )
          : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            ChoiceChip(
                label: const Text('Các khoản chi'),
                selected: !_showPayment,
                onSelected: (_) => setState(() => _showPayment = false)),
            ChoiceChip(
                label: const Text('Tài khoản & QR'),
                selected: _showPayment,
                onSelected: (_) => setState(() => _showPayment = true)),
          ]),
        ),
        Expanded(
            child: _showPayment
                ? PaymentSettingsPanel(
                    key: ValueKey(property.id),
                    propertyId: property.id,
                    propertyName: property.name,
                    canManage: canManage)
                : Column(
                    children: [
                      Material(
                        color: context.colors.neutralBg,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                icon: const Icon(AppIcons.chevronLeft),
                                onPressed: () => _changeMonth(-1),
                              ),
                              SizedBox(
                                width: 140,
                                child: Text(
                                  _periodLabel(_period),
                                  textAlign: TextAlign.center,
                                  style:
                                      Theme.of(context).textTheme.titleMedium,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(AppIcons.chevronRight),
                                onPressed: () => _changeMonth(1),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: expensesAsync.when(
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
                          error: (error, _) => Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(userErrorMessage(error)),
                            ),
                          ),
                          data: (expenses) {
                            final total = expenses.fold<int>(
                                0, (sum, e) => sum + e.amount);

                            if (expenses.isEmpty) {
                              return EmptyState(
                                icon: AppIcons.accountBalanceWallet,
                                title:
                                    'Chưa có chi phí nào trong ${_periodLabel(_period).toLowerCase()}',
                                message: canManage
                                    ? 'Bấm "Thêm chi phí" để ghi nhận tiền điện/nước khu chung, '
                                        'sửa chữa, lương, thuế... Ghi đủ chi phí giúp trang Báo cáo '
                                        'tính đúng lợi nhuận thực của nhà trọ.'
                                    : 'Chủ nhà trọ chưa ghi nhận chi phí nào trong kỳ này.',
                                actionLabel: canManage ? 'Thêm chi phí' : null,
                                onAction: canManage
                                    ? () => showDialog(
                                          context: context,
                                          builder: (_) => _ExpenseFormDialog(
                                            propertyId: property.id,
                                            initialDate: _period,
                                            onSaved: _invalidateAll,
                                          ),
                                        )
                                    : null,
                              );
                            }

                            return SingleChildScrollView(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 240,
                                    child: StatCard(
                                      title:
                                          'Tổng chi phí ${_periodLabel(_period).toLowerCase()}',
                                      value: formatCurrency(total),
                                      icon: AppIcons.accountBalanceWallet,
                                      color: context.colors.danger,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: DataTable(
                                      columns: const [
                                        DataColumn(label: Text('Ngày')),
                                        DataColumn(label: Text('Danh mục')),
                                        DataColumn(label: Text('Mô tả')),
                                        DataColumn(label: Text('Số tiền')),
                                        DataColumn(label: Text('')),
                                      ],
                                      rows: expenses.map((expense) {
                                        final d = expense.expenseDate;
                                        final dateLabel =
                                            '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
                                        return DataRow(
                                          cells: [
                                            DataCell(Text(dateLabel)),
                                            DataCell(
                                              StatusChip(
                                                label: expense.category.label,
                                                color: _categoryColor(
                                                    expense.category),
                                                dense: true,
                                              ),
                                            ),
                                            DataCell(Text(expense.description)),
                                            DataCell(
                                              Text(
                                                formatCurrency(expense.amount),
                                                style: const TextStyle(
                                                    fontWeight:
                                                        FontWeight.w600),
                                              ),
                                            ),
                                            DataCell(
                                              canManage
                                                  ? Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        IconButton(
                                                          icon: const Icon(
                                                              AppIcons.edit),
                                                          tooltip: 'Sửa',
                                                          onPressed: () =>
                                                              showDialog(
                                                            context: context,
                                                            builder: (_) =>
                                                                _ExpenseFormDialog(
                                                              propertyId:
                                                                  property.id,
                                                              initialDate:
                                                                  _period,
                                                              expense: expense,
                                                              onSaved:
                                                                  _invalidateAll,
                                                            ),
                                                          ),
                                                        ),
                                                        IconButton(
                                                          icon: const Icon(
                                                              AppIcons.delete),
                                                          tooltip: 'Xóa',
                                                          onPressed: () =>
                                                              _confirmDelete(
                                                                  context,
                                                                  expense),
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
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  )),
      ]),
    );
  }

  Future<void> _confirmDelete(BuildContext context, Expense expense) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa chi phí?'),
        content: Text(
          'Xóa khoản chi "${expense.description}" (${formatCurrency(expense.amount)})? '
          'Không thể hoàn tác.',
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
      await ref.read(expenseRepositoryProvider).deleteExpense(expense.id);
      _invalidateAll();
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Đã xóa chi phí.')));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(translateDbError(error))),
        );
      }
    }
  }
}

class _ExpenseFormDialog extends ConsumerStatefulWidget {
  const _ExpenseFormDialog({
    required this.propertyId,
    required this.initialDate,
    required this.onSaved,
    this.expense,
  });

  final String propertyId;
  final DateTime initialDate;
  final VoidCallback onSaved;
  final Expense? expense;

  @override
  ConsumerState<_ExpenseFormDialog> createState() => _ExpenseFormDialogState();
}

class _ExpenseFormDialogState extends ConsumerState<_ExpenseFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _descriptionCtrl;
  late final TextEditingController _amountCtrl;
  late ExpenseCategory _category;
  late DateTime _date;
  bool _submitting = false;

  bool get _isEdit => widget.expense != null;

  @override
  void initState() {
    super.initState();
    final e = widget.expense;
    _descriptionCtrl = TextEditingController(text: e?.description ?? '');
    _amountCtrl =
        TextEditingController(text: formatMoneyInput(e?.amount));
    _category = e?.category ?? ExpenseCategory.other;
    _date = e?.expenseDate ?? DateTime.now();
  }

  @override
  void dispose() {
    _descriptionCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);
    try {
      final repo = ref.read(expenseRepositoryProvider);
      final amount = parseMoney(_amountCtrl.text)!;
      if (_isEdit) {
        await repo.updateExpense(
          expenseId: widget.expense!.id,
          category: _category,
          description: _descriptionCtrl.text,
          amount: amount,
          expenseDate: _date,
        );
      } else {
        await repo.createExpense(
          propertyId: widget.propertyId,
          category: _category,
          description: _descriptionCtrl.text,
          amount: amount,
          expenseDate: _date,
        );
      }
      widget.onSaved();
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is ExpenseValidationException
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
    final dateLabel =
        '${_date.day.toString().padLeft(2, '0')}/${_date.month.toString().padLeft(2, '0')}/${_date.year}';

    return AlertDialog(
      title: Text(_isEdit ? 'Sửa chi phí' : 'Thêm chi phí'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<ExpenseCategory>(
                initialValue: _category,
                decoration: const InputDecoration(labelText: 'Danh mục'),
                items: ExpenseCategory.values
                    .map(
                        (c) => DropdownMenuItem(value: c, child: Text(c.label)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _category = v);
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _descriptionCtrl,
                decoration: const InputDecoration(
                  labelText: 'Mô tả *',
                  hintText: 'Ví dụ: Sửa máy bơm nước tầng 2',
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Bắt buộc' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amountCtrl,
                inputFormatters: const [MoneyInputFormatter()],
                decoration: const InputDecoration(labelText: 'Số tiền (đ) *'),
                keyboardType: TextInputType.number,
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
              InkWell(
                onTap: _pickDate,
                child: InputDecorator(
                  decoration:
                      const InputDecoration(labelText: 'Ngày phát sinh'),
                  child: Row(
                    children: [
                      Expanded(child: Text(dateLabel)),
                      const Icon(AppIcons.calendarToday, size: 18),
                    ],
                  ),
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
              : Text(_isEdit ? 'Lưu' : 'Thêm'),
        ),
      ],
    );
  }
}
