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
import '../../../shared/widgets/signature_pad.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../members/application/member_providers.dart';
import '../../room_assets/application/room_asset_providers.dart';
import '../../tenants/domain/contract.dart';
import '../application/handover_providers.dart';
import '../data/handover_repository.dart';
import '../domain/handover_report.dart';

final _dateFormat = DateFormat('dd/MM/yyyy');

AppSemanticColor _conditionColor(HandoverItemCondition condition) {
  switch (condition) {
    case HandoverItemCondition.newItem:
    case HandoverItemCondition.good:
      return AppSemanticColor.success;
    case HandoverItemCondition.worn:
      return AppSemanticColor.warning;
    case HandoverItemCondition.damaged:
    case HandoverItemCondition.missing:
      return AppSemanticColor.danger;
  }
}

/// Dialog "Biên bản bàn giao phòng": lịch sử các lần lập biên bản khi
/// nhận/trả phòng của MỘT hợp đồng, mỗi biên bản ghi lại tình trạng
/// từng tài sản và có thể ký tên hai bên. Chỉ `owner`/`manager` lập/
/// xóa được (xem `canManageProvider`); ký tên thì bên nào cũng ký được
/// (người thuê có thể không có tài khoản quản lý nên không gate ký).
class HandoverReportsDialog extends ConsumerWidget {
  const HandoverReportsDialog({super.key, required this.contract});

  final ContractView contract;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reportsAsync = ref.watch(handoverReportsProvider(contract.id));
    final canManage = ref.watch(canManageProvider);

    return AlertDialog(
      title: Text('Biên bản bàn giao — phòng ${contract.roomCode}'),
      content: SizedBox(
        width: 560,
        height: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: reportsAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) =>
                    Center(child: Text(userErrorMessage(error))),
                data: (reports) {
                  if (reports.isEmpty) {
                    return EmptyState(
                      icon: AppIcons.assignmentTurnedIn,
                      title: 'Chưa có biên bản nào',
                      message: canManage
                          ? 'Bấm "Lập biên bản" khi nhận phòng hoặc trả phòng.'
                          : 'Hợp đồng này chưa có biên bản bàn giao nào.',
                    );
                  }
                  return ListView.separated(
                    itemCount: reports.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final r = reports[index];
                      return _ReportTile(
                          contract: contract, report: r, canManage: canManage);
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
                    builder: (_) => _HandoverFormDialog(contract: contract),
                  ),
                  icon: const Icon(AppIcons.add),
                  label: const Text('Lập biên bản'),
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
}

class _ReportTile extends ConsumerWidget {
  const _ReportTile(
      {required this.contract, required this.report, required this.canManage});

  final ContractView contract;
  final HandoverReport report;
  final bool canManage;

  Future<void> _sign(BuildContext context, WidgetRef ref,
      {required bool isTenant}) async {
    final base64 = await SignaturePad.show(
      context,
      title: isTenant ? 'Người thuê ký tên' : 'Chủ nhà trọ ký tên',
    );
    if (base64 == null) return;
    try {
      await ref.read(handoverRepositoryProvider).signReport(
            reportId: report.id,
            isTenant: isTenant,
            base64Signature: base64,
          );
      ref.invalidate(handoverReportsProvider(contract.id));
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
        title: const Text('Xóa biên bản?'),
        content: const Text('Xóa biên bản bàn giao này? Không thể hoàn tác.'),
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
      await ref.read(handoverRepositoryProvider).deleteReport(report.id);
      ref.invalidate(handoverReportsProvider(contract.id));
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(translateDbError(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Row(
        children: [
          Expanded(
            child: Text(
              '${report.handoverType.label} • ${_dateFormat.format(report.handoverDate)}',
            ),
          ),
          StatusChip(
            label: report.isFullySigned ? 'Đã ký đủ' : 'Chưa ký đủ',
            color: report.isFullySigned
                ? AppSemanticColor.success
                : AppSemanticColor.warning,
            dense: true,
          ),
        ],
      ),
      subtitle:
          report.compensationAmount != null && report.compensationAmount! > 0
              ? Text('Đền bù: ${formatCurrency(report.compensationAmount!)}')
              : null,
      children: [
        for (final item in report.items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Expanded(child: Text(item.assetName)),
                StatusChip(
                  label: item.condition.label,
                  color: _conditionColor(item.condition),
                  dense: true,
                ),
              ],
            ),
          ),
        if (report.notes != null && report.notes!.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Ghi chú: ${report.notes}',
                style: TextStyle(color: context.colors.textSecondary)),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: report.tenantSignature != null
                  ? SignatureThumbnail(base64Png: report.tenantSignature!)
                  : OutlinedButton(
                      onPressed: () => _sign(context, ref, isTenant: true),
                      child: const Text('Ký (người thuê)'),
                    ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: report.landlordSignature != null
                  ? SignatureThumbnail(base64Png: report.landlordSignature!)
                  : OutlinedButton(
                      onPressed: () => _sign(context, ref, isTenant: false),
                      child: const Text('Ký (chủ nhà)'),
                    ),
            ),
            if (canManage)
              IconButton(
                icon: const Icon(AppIcons.delete, size: 20),
                tooltip: 'Xóa',
                onPressed: () => _confirmDelete(context, ref),
              ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _ItemDraft {
  _ItemDraft(
      {required this.assetName, required this.condition, this.roomAssetId});

  String assetName;
  final String? roomAssetId;
  HandoverItemCondition condition;
  String? note;
}

class _HandoverFormDialog extends ConsumerStatefulWidget {
  const _HandoverFormDialog({required this.contract});

  final ContractView contract;

  @override
  ConsumerState<_HandoverFormDialog> createState() =>
      _HandoverFormDialogState();
}

class _HandoverFormDialogState extends ConsumerState<_HandoverFormDialog> {
  HandoverType _type = HandoverType.checkIn;
  DateTime _date = DateTime.now();
  final _notesCtrl = TextEditingController();
  final _compensationCtrl = TextEditingController();
  List<_ItemDraft>? _items;
  bool _submitting = false;

  @override
  void dispose() {
    _notesCtrl.dispose();
    _compensationCtrl.dispose();
    super.dispose();
  }

  void _initItemsFromAssets(List assets) {
    _items ??= assets
        .map<_ItemDraft>((a) => _ItemDraft(
              assetName: a.name as String,
              roomAssetId: a.id as String,
              condition:
                  HandoverItemCondition.fromDb((a.condition.dbValue as String)),
            ))
        .toList();
  }

  void _addFreeItem() {
    setState(() {
      _items ??= [];
      _items!.add(
          _ItemDraft(assetName: '', condition: HandoverItemCondition.good));
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now().subtract(const Duration(days: 365 * 3)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _submit() async {
    final items = _items ?? [];
    final validItems =
        items.where((i) => i.assetName.trim().isNotEmpty).toList();
    if (validItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cần ít nhất một mục tài sản.')));
      return;
    }
    setState(() => _submitting = true);
    final compensation = _compensationCtrl.text.trim().isEmpty
        ? null
        : parseMoney(_compensationCtrl.text);
    try {
      await ref.read(handoverRepositoryProvider).createReport(
            contractId: widget.contract.id,
            handoverType: _type,
            handoverDate: _date,
            notes:
                _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
            compensationAmount: compensation,
            items: validItems
                .map((i) => HandoverReportItem(
                      roomAssetId: i.roomAssetId,
                      assetName: i.assetName.trim(),
                      condition: i.condition,
                      note: i.note,
                    ))
                .toList(),
          );
      ref.invalidate(handoverReportsProvider(widget.contract.id));
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is HandoverValidationException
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
    final assetsAsync = ref.watch(roomAssetsProvider(widget.contract.roomId));

    return AlertDialog(
      title: const Text('Lập biên bản bàn giao'),
      content: SizedBox(
        width: 480,
        height: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<HandoverType>(
                    initialValue: _type,
                    decoration:
                        const InputDecoration(labelText: 'Loại biên bản'),
                    items: HandoverType.values
                        .map((t) =>
                            DropdownMenuItem(value: t, child: Text(t.label)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _type = v);
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: InkWell(
                    onTap: _pickDate,
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: 'Ngày'),
                      child: Text(_dateFormat.format(_date)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text('Tình trạng tài sản',
                style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Expanded(
              child: assetsAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) =>
                    Center(child: Text(userErrorMessage(error))),
                data: (assets) {
                  _initItemsFromAssets(assets);
                  final items = _items!;
                  return ListView(
                    children: [
                      for (var i = 0; i < items.length; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: items[i].roomAssetId != null
                                    ? Text(items[i].assetName)
                                    : TextFormField(
                                        initialValue: items[i].assetName,
                                        decoration: const InputDecoration(
                                          isDense: true,
                                          hintText: 'Tên tài sản',
                                        ),
                                        onChanged: (v) =>
                                            items[i].assetName = v,
                                      ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: DropdownButtonFormField<
                                    HandoverItemCondition>(
                                  initialValue: items[i].condition,
                                  isDense: true,
                                  decoration:
                                      const InputDecoration(isDense: true),
                                  items: HandoverItemCondition.values
                                      .map((c) => DropdownMenuItem(
                                          value: c, child: Text(c.label)))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => items[i].condition = v);
                                    }
                                  },
                                ),
                              ),
                              IconButton(
                                icon: const Icon(AppIcons.close, size: 18),
                                onPressed: () =>
                                    setState(() => items.removeAt(i)),
                              ),
                            ],
                          ),
                        ),
                      TextButton.icon(
                        onPressed: _addFreeItem,
                        icon: const Icon(AppIcons.add, size: 18),
                        label: const Text('Thêm mục khác'),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _compensationCtrl,
                    inputFormatters: const [MoneyInputFormatter()],
                    decoration: const InputDecoration(labelText: 'Đền bù (đ)'),
                    keyboardType: TextInputType.number,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _notesCtrl,
              decoration: const InputDecoration(labelText: 'Ghi chú'),
              maxLines: 2,
            ),
          ],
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
              : const Text('Lưu biên bản'),
        ),
      ],
    );
  }
}
