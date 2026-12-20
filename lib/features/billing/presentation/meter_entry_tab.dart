import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/db_error_translator.dart';
import '../../../core/utils/user_error.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../members/application/member_providers.dart';
import '../application/billing_providers.dart';
import '../data/meter_photo_picker.dart';
import '../domain/meter_correction.dart';
import '../domain/meter_sheet.dart';
import '../domain/meter_type.dart';
import 'widgets/meter_correction_dialog.dart';

String _month(DateTime d) => 'T${d.month}/${d.year}';

String _when(DateTime d) => '${d.day.toString().padLeft(2, '0')}/'
    '${d.month.toString().padLeft(2, '0')}/${d.year}';

double? parseMeter(String text) {
  final t = text.trim().replaceAll(' ', '').replaceAll(',', '.');
  if (t.isEmpty) return null;
  final v = double.tryParse(t);
  return v == null || v.isNaN || v < 0 ? null : v;
}

enum _Filter { all, missing, check }

/// Trạng thái đang gõ của một phòng.
class _Draft {
  _Draft(MeterSheetCell cell) {
    reset(cell);
  }

  final end = TextEditingController();
  final start = TextEditingController();
  final reason = TextEditingController();
  final focus = FocusNode();
  String? saveError;

  static String _text(double? v) => v == null ? '' : formatMeter(v);

  void reset(MeterSheetCell cell) {
    end.text = _text(cell.currentValue);
    // Số đầu luôn hiện: số đã dùng (nhập tay hoặc số cuối lần ghi trước).
    start.text = _text(cell.start);
    reason.clear();
    saveError = null;
  }

  void dispose() {
    end.dispose();
    start.dispose();
    reason.dispose();
    focus.dispose();
  }
}

/// Kết quả kiểm tra một dòng đang nhập.
class _Check {
  const _Check({
    this.start,
    this.end,
    this.error,
    this.reasonError,
    this.dirty = false,
    this.edit = false,
    this.editable = true,
  });
  final double? start, end;
  final String? error;

  /// Sửa số đã lưu mà chưa ghi lý do.
  final String? reasonError;

  /// Có thay đổi chưa lưu.
  final bool dirty;

  /// Thay đổi một chỉ số ĐÃ LƯU (cần lý do, được ghi nhật ký).
  final bool edit;

  /// Người dùng được sửa dòng này.
  final bool editable;

  bool get blocked => error != null || reasonError != null;

  double? get consumption =>
      start == null || end == null || end! < start! ? null : end! - start!;
}

/// Nhập chỉ số một loại đồng hồ (điện hoặc nước) cho cả nhà trọ trong kỳ.
///
/// Số cuối lần ghi trước tự thành số đầu kỳ này, nhưng vẫn sửa được (lưu
/// thành số đầu nhập tay). Sửa số đã lưu, của tháng nào cũng được, phải ghi lý
/// do; dòng đó được đánh dấu "Đã chỉnh sửa". Chỉ số đã dùng trong hóa đơn phát
/// hành chỉ chủ trọ sửa được, và các hóa đơn liên quan được tính lại.
class MeterEntryTab extends ConsumerStatefulWidget {
  const MeterEntryTab({
    super.key,
    required this.type,
    required this.period,
    this.rate,
  });

  final MeterType type;
  final DateTime period;

  /// Đơn giá hiện hành (đ/đơn vị) để tạm tính; `null` khi chưa cài.
  final int? rate;

  @override
  ConsumerState<MeterEntryTab> createState() => _MeterEntryTabState();
}

class _MeterEntryTabState extends ConsumerState<MeterEntryTab> {
  final _drafts = <String, _Draft>{};
  final _search = TextEditingController();
  _Filter _filter = _Filter.all;
  bool _saving = false;

  @override
  void dispose() {
    for (final d in _drafts.values) {
      d.dispose();
    }
    _search.dispose();
    super.dispose();
  }

  _Draft _draft(MeterSheetRow row) =>
      _drafts.putIfAbsent(row.roomId, () => _Draft(row.cell(widget.type)));

  _Check _check(MeterSheetRow row, {required bool isOwner}) {
    final cell = row.cell(widget.type);
    final d = _draft(row);
    final editable = !row.locked || isOwner;
    final endText = d.end.text.trim(), startText = d.start.text.trim();
    final end = parseMeter(endText);
    final start = parseMeter(startText);
    final saved = cell.currentValue != null;

    final bool dirty;
    if (!editable) {
      dirty = false;
    } else if (saved) {
      dirty = end != cell.currentValue || start != cell.start;
    } else {
      dirty = endText.isNotEmpty;
    }
    final edit = saved && dirty;

    String? error;
    if (endText.isNotEmpty && end == null) {
      error = 'Số cuối không hợp lệ';
    } else if (startText.isNotEmpty && start == null) {
      error = 'Số đầu không hợp lệ';
    } else if (edit && end == null) {
      error = 'Cần nhập số cuối';
    } else if (end != null && start == null) {
      error = 'Cần nhập số đầu kỳ';
    } else if (end != null && start != null && end < start) {
      error = 'Số cuối nhỏ hơn số đầu';
    }
    final reason = d.reason.text.trim();
    final reasonError = !edit
        ? null
        : reason.length < 3
            ? 'Cần ghi lý do chỉnh sửa'
            : reason.length > 300
                ? 'Lý do tối đa 300 ký tự'
                : null;
    return _Check(
      start: start,
      end: end,
      error: error ?? d.saveError,
      reasonError: reasonError,
      dirty: dirty,
      edit: edit,
      editable: editable,
    );
  }

  /// Số đầu cần lưu: `null` khi bằng số cuối lần ghi trước (giữ tự nối).
  double? _startToSave(MeterSheetCell cell, double? start) =>
      cell.previousValue != null && start == cell.previousValue ? null : start;

  Future<void> _saveAll(List<MeterSheetRow> rows, bool isOwner) async {
    final targets = [
      for (final row in rows)
        if (_check(row, isOwner: isOwner) case final c
            when c.dirty && !c.blocked)
          (row, c),
    ];
    if (targets.isEmpty) return;
    setState(() => _saving = true);
    final repo = ref.read(billingRepositoryProvider);
    var created = 0, edited = 0, failed = 0;

    // 1. Chỉ số mới: lưu thẳng.
    for (final (row, c) in targets.where((t) => !t.$2.edit)) {
      final d = _draft(row);
      final cell = row.cell(widget.type);
      try {
        await repo.saveMeterReading(
          roomId: row.roomId,
          type: widget.type,
          periodMonth: widget.period,
          value: c.end!,
          startValue: _startToSave(cell, c.start),
        );
        d.saveError = null;
        created++;
      } catch (error) {
        d.saveError = translateDbError(error);
        failed++;
      }
    }

    // 2. Sửa số đã lưu: xem trước ảnh hưởng tới hóa đơn, hỏi lại nếu có.
    final edits = targets.where((t) => t.$2.edit).toList();
    final previews = <(MeterSheetRow, _Check, MeterCorrectionResult)>[];
    for (final (row, c) in edits) {
      try {
        previews.add((
          row,
          c,
          await repo.correctMeterReading(
            roomId: row.roomId,
            type: widget.type,
            periodMonth: widget.period,
            startValue: c.start,
            endValue: c.end!,
          )
        ));
      } catch (error) {
        _draft(row).saveError = translateDbError(error);
        failed++;
      }
    }
    final touching = [
      for (final p in previews)
        if (p.$3.invoices.isNotEmpty) p,
    ];
    var confirmed = true;
    if (touching.isNotEmpty && mounted) {
      // Đang chờ người dùng quyết định: không hiện vòng xoay phía sau.
      setState(() => _saving = false);
      confirmed = await _confirmInvoiceChanges(touching);
      if (!mounted) return;
      setState(() => _saving = true);
    }
    if (confirmed) {
      for (final (row, c, _) in previews) {
        final d = _draft(row);
        try {
          await repo.correctMeterReading(
            roomId: row.roomId,
            type: widget.type,
            periodMonth: widget.period,
            startValue: c.start,
            endValue: c.end!,
            reason: d.reason.text.trim(),
            apply: true,
          );
          d.saveError = null;
          edited++;
        } catch (error) {
          d.saveError = translateDbError(error);
          failed++;
        }
      }
    }

    if (created + edited > 0) refreshAfterMeterCorrection(ref);
    if (!mounted) return;
    setState(() => _saving = false);
    final type = widget.type.label.toLowerCase();
    final parts = [
      if (created > 0) 'Đã lưu chỉ số $type $created phòng',
      if (edited > 0) 'đã chỉnh sửa $edited phòng',
      if (!confirmed) 'chưa lưu phần chỉnh sửa',
      if (failed > 0) '$failed phòng chưa lưu được — xem dòng báo đỏ',
    ];
    if (parts.isEmpty) return;
    final text = parts.join(', ');
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${text[0].toUpperCase()}${text.substring(1)}.')));
  }

  Future<bool> _confirmInvoiceChanges(
      List<(MeterSheetRow, _Check, MeterCorrectionResult)> items) async {
    final unit = widget.type.unit;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) {
        final muted =
            TextStyle(color: context.colors.textSecondary, fontSize: 12);
        return AlertDialog(
          title: const Text('Chỉnh sửa sẽ tính lại hóa đơn'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                      'Tiền ${widget.type.label.toLowerCase()} của các hóa đơn '
                      'dưới đây được tính lại theo chỉ số mới; khoản đã thu giữ '
                      'nguyên. Người thuê thấy số tiền mới ngay.',
                      style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 12),
                  for (final (row, _, p) in items)
                    for (final inv in p.invoices)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          border: Border.all(color: context.colors.border),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Expanded(
                                child: Text(
                                    'Phòng ${row.roomCode} · Hóa đơn '
                                    '${_month(inv.periodMonth)}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                              ),
                              Text(
                                  inv.difference >= 0
                                      ? '+${formatCurrency(inv.difference)}'
                                      : '−${formatCurrency(-inv.difference)}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700)),
                            ]),
                            const SizedBox(height: 4),
                            Text(
                                '${formatMeter(inv.oldQuantity)} → '
                                '${formatMeter(inv.newQuantity)} $unit · Tổng '
                                '${formatCurrency(inv.oldTotal)} → '
                                '${formatCurrency(inv.newTotal)}',
                                style: muted),
                            Text(
                                'Đã thu ${formatCurrency(inv.paidAmount)} · '
                                'Còn phải thu ${formatCurrency(inv.remaining)}',
                                style: muted),
                          ],
                        ),
                      ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Hủy')),
            FilledButton(
                key: const ValueKey('meter-edit-confirm'),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Lưu và tính lại')),
          ],
        );
      },
    );
    return ok == true;
  }

  void _discard(List<MeterSheetRow> rows) => setState(() {
        for (final row in rows) {
          _draft(row).reset(row.cell(widget.type));
        }
      });

  @override
  Widget build(BuildContext context) {
    final isOwner = ref.watch(isOwnerProvider);
    // Dữ liệu mới về (sau khi lưu/tải lại): đồng bộ những dòng không còn
    // thay đổi dở. Làm trong listener để không sửa ô nhập giữa lúc dựng.
    ref.listen(meterSheetProvider(widget.period), (_, next) {
      final rows = next.valueOrNull;
      if (rows == null) return;
      setState(() {
        for (final row in rows) {
          final d = _drafts[row.roomId];
          if (d != null &&
              d.saveError == null &&
              !_check(row, isOwner: isOwner).dirty) {
            d.reset(row.cell(widget.type));
          }
        }
      });
    });
    return ref.watch(meterSheetProvider(widget.period)).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => EmptyState(
              icon: AppIcons.cloudOff,
              title: 'Chưa tải được bảng chỉ số',
              message: userErrorMessage(e),
              actionLabel: 'Tải lại',
              onAction: () =>
                  ref.invalidate(meterSheetProvider(widget.period))),
          data: (rows) {
            if (rows.isEmpty) {
              return EmptyState(
                icon: AppIcons.speed,
                title: 'Chưa có phòng nào đang cho thuê',
                message:
                    'Tạo hợp đồng cho thuê trước để nhập chỉ số ${widget.type.label.toLowerCase()}.',
              );
            }
            return _buildSheet(context, rows, isOwner);
          },
        );
  }

  Widget _buildSheet(
      BuildContext context, List<MeterSheetRow> rows, bool isOwner) {
    final checks = {
      for (final r in rows) r.roomId: _check(r, isOwner: isOwner)
    };
    final recorded = rows
        .where((r) =>
            checks[r.roomId]!.end != null ||
            r.cell(widget.type).currentValue != null)
        .length;
    final missing = rows.where((r) => checks[r.roomId]!.end == null).toList();
    final problems = rows
        .where((r) =>
            checks[r.roomId]!.error != null ||
            checks[r.roomId]!.reasonError != null)
        .toList();
    final dirty = rows.where((r) => checks[r.roomId]!.dirty).toList();
    final needReason =
        dirty.where((r) => checks[r.roomId]!.reasonError != null).length;
    final total =
        checks.values.fold<double>(0, (s, c) => s + (c.consumption ?? 0));
    final query = _search.text.trim().toLowerCase();
    final visible = [
      for (final r in switch (_filter) {
        _Filter.all => rows,
        _Filter.missing => missing,
        _Filter.check => problems,
      })
        if (query.isEmpty || r.roomCode.toLowerCase().contains(query)) r,
    ];
    // 3 tháng trước kỳ đang nhập: để báo số tăng/giảm bất thường ngay khi gõ.
    final history = ref
            .watch(meterUsageProvider((
              from: DateTime(widget.period.year, widget.period.month - 3),
              to: DateTime(widget.period.year, widget.period.month - 1),
            )))
            .valueOrNull ??
        const <MeterUsage>[];
    final photos =
        ref.watch(meterPhotosProvider(widget.period)).valueOrNull ?? const {};
    final unit = widget.type.unit;
    final isElectric = widget.type == MeterType.electricity;
    final accent = isElectric ? context.colors.warning : context.colors.info;

    return Column(children: [
      Expanded(
        child: CustomScrollView(slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Wrap(spacing: 12, runSpacing: 12, children: [
                _Tile(
                    icon: AppIcons.assignmentTurnedIn,
                    label: 'Đã ghi',
                    value: '$recorded/${rows.length} phòng',
                    color: accent,
                    progress: rows.isEmpty ? 0 : recorded / rows.length),
                _Tile(
                    icon: isElectric ? AppIcons.bolt : AppIcons.waterDrop,
                    label: 'Tổng tiêu thụ',
                    value: '${formatMeter(total)} $unit',
                    color: accent),
                _Tile(
                    icon: AppIcons.payments,
                    label: widget.rate == null
                        ? 'Chưa cài đơn giá'
                        : 'Tạm tính · ${formatCurrency(widget.rate!)}/$unit',
                    value: widget.rate == null
                        ? '—'
                        : formatCurrency((total * widget.rate!).round()),
                    color: accent),
              ]),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 200,
                    child: TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                          isDense: true,
                          prefixIcon: Icon(AppIcons.search, size: 18),
                          hintText: 'Tìm phòng'),
                    ),
                  ),
                  ChoiceChip(
                      label: Text('Tất cả ${rows.length}'),
                      selected: _filter == _Filter.all,
                      onSelected: (_) => setState(() => _filter = _Filter.all)),
                  ChoiceChip(
                      label: Text('Chưa nhập ${missing.length}'),
                      selected: _filter == _Filter.missing,
                      onSelected: (_) =>
                          setState(() => _filter = _Filter.missing)),
                  ChoiceChip(
                      label: Text('Cần kiểm tra ${problems.length}'),
                      selected: _filter == _Filter.check,
                      onSelected: (_) =>
                          setState(() => _filter = _Filter.check)),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            sliver: SliverList.separated(
              itemCount: visible.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final row = visible[index];
                final next =
                    index + 1 < visible.length ? visible[index + 1] : null;
                return _MeterRow(
                  key: ValueKey('meter-${widget.type.dbValue}-${row.roomId}'),
                  row: row,
                  type: widget.type,
                  draft: _draft(row),
                  check: checks[row.roomId]!,
                  rate: widget.rate,
                  baseline: usageBaseline(
                      history, row.roomId, widget.type, widget.period),
                  period: widget.period,
                  photoPath: photos['${row.roomId}|${widget.type.dbValue}'],
                  onChanged: () => setState(() => _draft(row).saveError = null),
                  onNext: () {
                    if (next != null && checks[next.roomId]!.editable) {
                      _draft(next).focus.requestFocus();
                    } else {
                      FocusScope.of(context).unfocus();
                    }
                  },
                );
              },
            ),
          ),
        ]),
      ),
      AnimatedSize(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        child: dirty.isEmpty
            ? const SizedBox(width: double.infinity)
            : Material(
                elevation: 6,
                color: context.colors.surfaceRaised,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                    child: Row(children: [
                      Icon(AppIcons.edit, size: 18, color: accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${dirty.length} phòng chưa lưu'
                          '${needReason > 0 ? ' · $needReason cần ghi lý do' : dirty.any((r) => checks[r.roomId]!.error != null) ? ' · có dòng cần sửa' : ''}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      TextButton(
                          onPressed: _saving ? null : () => _discard(dirty),
                          child: const Text('Hoàn tác')),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        key: const ValueKey('meter-save-all'),
                        onPressed:
                            _saving ? null : () => _saveAll(rows, isOwner),
                        icon: _saving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(AppIcons.save, size: 18),
                        label: const Text('Lưu tất cả'),
                      ),
                    ]),
                  ),
                ),
              ),
      ),
    ]);
  }
}

class _Tile extends StatelessWidget {
  const _Tile(
      {required this.icon,
      required this.label,
      required this.value,
      required this.color,
      this.progress});
  final IconData icon;
  final String label, value;
  final Color color;
  final double? progress;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 220,
        height: 82,
        child: Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                    color: color.withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, size: 20, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: context.colors.textSecondary, fontSize: 12)),
                    const SizedBox(height: 2),
                    Text(value,
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w700)),
                    if (progress != null) ...[
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 4,
                            color: color,
                            backgroundColor: color.withValues(alpha: .15)),
                      ),
                    ],
                  ],
                ),
              ),
            ]),
          ),
        ),
      );
}

class _MeterRow extends StatelessWidget {
  const _MeterRow({
    super.key,
    required this.row,
    required this.type,
    required this.draft,
    required this.check,
    required this.onChanged,
    required this.onNext,
    this.rate,
    this.baseline,
    required this.period,
    this.photoPath,
  });

  final DateTime period;

  /// Ảnh đồng hồ đã gắn với chỉ số này (đường dẫn trong kho ảnh).
  final String? photoPath;

  /// Trung bình tiêu thụ 3 tháng trước, để báo số bất thường khi nhập.
  final double? baseline;
  final MeterSheetRow row;
  final MeterType type;
  final _Draft draft;
  final _Check check;
  final int? rate;
  final VoidCallback onChanged;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final cell = row.cell(type);
    final muted = TextStyle(color: context.colors.textSecondary, fontSize: 12);
    final inputFormatters = [
      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
    ];
    final error = check.error;
    final editable = check.editable;
    final saved = !check.dirty && cell.currentValue != null && error == null;
    final consumption = check.consumption;
    final alert =
        error == null ? usageAlert(consumption, baseline, type) : null;
    final lastEdit = cell.lastEdit;

    final room = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(row.roomCode,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        Text(
            row.locked
                ? 'Đã lập hóa đơn'
                : !row.hasContract
                    ? 'Đã trả phòng'
                    : row.floor == null
                        ? 'Đang thuê'
                        : 'Tầng ${row.floor}',
            style: muted),
        if (cell.editCount > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Tooltip(
              message: lastEdit == null
                  ? 'Đã chỉnh sửa ${cell.editCount} lần'
                  : 'Sửa lần cuối: ${lastEdit.reason}\n'
                      '${lastEdit.by} · ${_when(lastEdit.at)}'
                      '${cell.editCount > 1 ? ' · ${cell.editCount} lần sửa' : ''}',
              child: Container(
                key: ValueKey('meter-edited-${row.roomId}'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                    color: context.colors.infoBg,
                    borderRadius: BorderRadius.circular(999)),
                child: Text('Đã chỉnh sửa',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: context.colors.info)),
              ),
            ),
          ),
      ],
    );

    final prev = cell.previousValue;
    final chained = prev != null && check.start == prev;
    final start = TextField(
      key: ValueKey('meter-start-${row.roomId}'),
      controller: draft.start,
      enabled: editable,
      inputFormatters: inputFormatters,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      onChanged: (_) => onChanged(),
      decoration: InputDecoration(
        isDense: true,
        labelText: 'Số đầu',
        helperText: prev == null
            ? 'Lần đầu ghi'
            : chained
                ? 'Cuối ${_month(cell.previousPeriod!)}'
                : 'Nhập tay',
        suffixIcon: prev == null || chained || !editable
            ? null
            : IconButton(
                tooltip:
                    'Dùng số cuối ${_month(cell.previousPeriod!)} (${formatMeter(prev)})',
                icon: const Icon(AppIcons.undo, size: 18),
                onPressed: () {
                  draft.start.text = formatMeter(prev);
                  onChanged();
                },
              ),
      ),
    );

    final end = TextField(
      key: ValueKey('meter-end-${row.roomId}'),
      controller: draft.end,
      focusNode: draft.focus,
      enabled: editable,
      inputFormatters: inputFormatters,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.next,
      onChanged: (_) => onChanged(),
      onSubmitted: (_) => onNext(),
      decoration: InputDecoration(
        isDense: true,
        labelText: 'Số cuối',
        suffixText: type.unit,
        errorText: error,
        errorMaxLines: 2,
      ),
    );

    final reason = !check.edit
        ? null
        : TextField(
            key: ValueKey('meter-reason-${row.roomId}'),
            controller: draft.reason,
            maxLength: 300,
            onChanged: (_) => onChanged(),
            decoration: InputDecoration(
              isDense: true,
              labelText: 'Lý do chỉnh sửa',
              hintText: 'Ví dụ: ghi nhầm số, đọc sai đồng hồ',
              counterText: '',
              prefixIcon: const Icon(AppIcons.edit, size: 18),
              errorText: check.reasonError,
              helperText: row.locked
                  ? 'Hóa đơn kỳ này sẽ được tính lại theo số mới'
                  : null,
            ),
          );

    final usage = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
            consumption == null
                ? '—'
                : '${formatMeter(consumption)} ${type.unit}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        Text(
            consumption == null || rate == null
                ? 'Tiêu thụ'
                : formatCurrency((consumption * rate!).round()),
            style: muted),
        if (alert != null)
          Tooltip(
            message: '$alert. Kiểm tra lại đồng hồ hoặc rò rỉ.',
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(AppIcons.warningAmber,
                  size: 14, color: context.colors.warning),
              const SizedBox(width: 2),
              Text('Bất thường',
                  key: ValueKey('meter-alert-${row.roomId}'),
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: context.colors.warning)),
            ]),
          ),
      ],
    );

    final status = SizedBox(
      width: 28,
      child: !editable
          ? Tooltip(
              message:
                  'Đã phát hành hóa đơn kỳ này — chỉ chủ trọ được chỉnh sửa',
              child: Icon(AppIcons.lock,
                  size: 18, color: context.colors.textSecondary))
          : error != null
              ? Icon(AppIcons.error, size: 18, color: context.colors.danger)
              : check.dirty
                  ? Tooltip(
                      message: 'Chưa lưu',
                      child: Icon(AppIcons.edit,
                          size: 18, color: context.colors.warning))
                  : row.locked
                      ? Tooltip(
                          message: 'Đã lập hóa đơn — sửa sẽ tính lại hóa đơn',
                          child: Icon(AppIcons.receiptLong,
                              size: 18, color: context.colors.textSecondary))
                      : saved
                          ? Tooltip(
                              message: 'Đã lưu',
                              child: Icon(AppIcons.checkCircle,
                                  size: 18, color: context.colors.success))
                          : const SizedBox.shrink(),
    );

    final photo = _MeterPhoto(
      roomId: row.roomId,
      roomCode: row.roomCode,
      type: type,
      period: period,
      path: photoPath,
      saved: cell.currentValue != null && !check.dirty,
    );

    final border = error != null || check.reasonError != null
        ? context.colors.danger
        : check.dirty
            ? context.colors.warning
            : context.colors.border;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      decoration: BoxDecoration(
        color: editable ? context.colors.surface : context.colors.neutralBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: LayoutBuilder(builder: (context, box) {
        if (box.maxWidth >= 640) {
          return Column(mainAxisSize: MainAxisSize.min, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 110, child: room),
              const SizedBox(width: 12),
              SizedBox(width: 170, child: start),
              const SizedBox(width: 12),
              SizedBox(width: 220, child: end),
              const Spacer(),
              SizedBox(width: 130, child: usage),
              const SizedBox(width: 4),
              photo,
              Padding(padding: const EdgeInsets.only(top: 10), child: status),
            ]),
            if (reason != null)
              Padding(
                padding: const EdgeInsets.only(left: 122, top: 10, right: 36),
                child: reason,
              ),
          ]);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(child: room),
              usage,
              const SizedBox(width: 4),
              photo,
              status,
            ]),
            const SizedBox(height: 10),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: start),
              const SizedBox(width: 12),
              Expanded(child: end),
            ]),
            if (reason != null) ...[
              const SizedBox(height: 10),
              reason,
            ],
          ],
        );
      }),
    );
  }
}

/// Nút ảnh đồng hồ của một chỉ số: chụp và gắn ảnh khi chỉ số đã lưu, bấm vào
/// ảnh đã gắn để xem hoặc chụp lại. Ảnh là bằng chứng khi người thuê thắc mắc.
class _MeterPhoto extends ConsumerStatefulWidget {
  const _MeterPhoto({
    required this.roomId,
    required this.roomCode,
    required this.type,
    required this.period,
    required this.path,
    required this.saved,
  });

  final String roomId, roomCode;
  final MeterType type;
  final DateTime period;
  final String? path;
  final bool saved;

  @override
  ConsumerState<_MeterPhoto> createState() => _MeterPhotoState();
}

class _MeterPhotoState extends ConsumerState<_MeterPhoto> {
  bool _busy = false;

  Future<void> _capture() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final image = await pickMeterPhoto();
      if (image == null) return;
      await ref.read(billingRepositoryProvider).uploadMeterPhoto(
            roomId: widget.roomId,
            type: widget.type,
            period: widget.period,
            bytes: image.bytes,
            mimeType: image.mimeType,
          );
      ref.invalidate(meterPhotosProvider(widget.period));
      messenger.showSnackBar(SnackBar(
          content: Text('Đã lưu ảnh đồng hồ phòng ${widget.roomCode}.')));
    } on FormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(userErrorMessage(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _view() async {
    final retake = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Đồng hồ ${widget.type.label.toLowerCase()} phòng '
            '${widget.roomCode} · ${_month(widget.period)}'),
        content: SizedBox(
          width: 480,
          child: FutureBuilder<String>(
            future:
                ref.read(billingRepositoryProvider).meterPhotoUrl(widget.path!),
            builder: (context, snap) {
              if (snap.hasError) {
                return const Text('Không tải được ảnh. Thử lại sau.');
              }
              if (!snap.hasData) {
                return const SizedBox(
                    height: 200,
                    child: Center(child: CircularProgressIndicator()));
              }
              return ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: InteractiveViewer(
                  child: Image.network(snap.data!,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) =>
                          const Text('Không tải được ảnh. Thử lại sau.')),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton.icon(
              onPressed: () => Navigator.pop(context, true),
              icon: const Icon(AppIcons.photoCamera, size: 18),
              label: const Text('Chụp lại')),
          FilledButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Đóng')),
        ],
      ),
    );
    if (retake == true && mounted) await _capture();
  }

  @override
  Widget build(BuildContext context) {
    if (!meterPhotoSupported && widget.path == null) {
      return const SizedBox(width: 4);
    }
    if (_busy) {
      return const SizedBox(
          width: 40,
          height: 40,
          child: Padding(
              padding: EdgeInsets.all(11),
              child: CircularProgressIndicator(strokeWidth: 2)));
    }
    final has = widget.path != null;
    return IconButton(
      key: ValueKey('meter-photo-${widget.roomId}'),
      tooltip: has
          ? 'Xem ảnh đồng hồ'
          : widget.saved
              ? 'Chụp ảnh đồng hồ'
              : 'Lưu chỉ số trước rồi chụp ảnh đồng hồ',
      onPressed: has ? _view : (widget.saved ? _capture : null),
      icon: Icon(has ? AppIcons.image : AppIcons.photoCamera,
          size: 20, color: has ? context.colors.info : null),
    );
  }
}
