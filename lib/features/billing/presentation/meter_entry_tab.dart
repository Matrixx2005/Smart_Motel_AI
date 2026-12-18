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
import '../domain/meter_sheet.dart';
import '../domain/meter_type.dart';
import 'widgets/meter_correction_dialog.dart';

String _month(DateTime d) => 'T${d.month}/${d.year}';

double? parseMeter(String text) {
  final t = text.trim().replaceAll(' ', '').replaceAll(',', '.');
  if (t.isEmpty) return null;
  final v = double.tryParse(t);
  return v == null || v.isNaN || v < 0 ? null : v;
}

enum _Filter { all, missing, check }

/// Trạng thái đang gõ của một phòng.
class _Draft {
  _Draft(MeterSheetCell cell)
      : end = TextEditingController(text: _text(cell.currentValue)),
        start = TextEditingController(text: _text(cell.manualStart)),
        manual = cell.manualStart != null || cell.previousValue == null;

  final TextEditingController end;
  final TextEditingController start;
  final focus = FocusNode();
  bool manual;
  String? saveError;

  /// Lưu bị chặn vì chỉ số đã dùng trong một hóa đơn phát hành (thường là
  /// hóa đơn kỳ sau) — chủ trọ phải mở khóa để sửa.
  bool frozen = false;

  static String _text(double? v) => v == null ? '' : formatMeter(v);

  void reset(MeterSheetCell cell) {
    end.text = _text(cell.currentValue);
    start.text = _text(cell.manualStart);
    manual = cell.manualStart != null || cell.previousValue == null;
    saveError = null;
    frozen = false;
  }

  void dispose() {
    end.dispose();
    start.dispose();
    focus.dispose();
  }
}

/// Kết quả kiểm tra một dòng đang nhập.
class _Check {
  const _Check({this.start, this.end, this.error, this.dirty = false});
  final double? start, end;
  final String? error;
  final bool dirty;
  double? get consumption =>
      start == null || end == null || end! < start! ? null : end! - start!;
}

/// Nhập chỉ số một loại đồng hồ (điện hoặc nước) cho cả nhà trọ trong kỳ.
/// Số đầu tự lấy từ số cuối lần ghi trước; chỉ nhập tay khi phòng mới hoặc
/// thay đồng hồ.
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

  _Check _check(MeterSheetRow row) {
    final cell = row.cell(widget.type);
    final d = _draft(row);
    final end = parseMeter(d.end.text);
    final start = d.manual ? parseMeter(d.start.text) : cell.previousValue;
    final endChanged = d.end.text.trim().isNotEmpty && end != cell.currentValue;
    final manualStart = d.manual ? start : null;
    final startChanged =
        d.end.text.trim().isNotEmpty && manualStart != cell.manualStart;
    final dirty = !row.locked && (endChanged || startChanged);
    String? error;
    if (d.end.text.trim().isNotEmpty && end == null) {
      error = 'Số cuối không hợp lệ';
    } else if (d.manual && d.start.text.trim().isNotEmpty && start == null) {
      error = 'Số đầu không hợp lệ';
    } else if (end != null && start == null) {
      error = 'Cần nhập số đầu kỳ';
    } else if (end != null && start != null && end < start) {
      error = 'Số cuối nhỏ hơn số đầu';
    }
    return _Check(
        start: start, end: end, error: error ?? d.saveError, dirty: dirty);
  }

  Future<void> _saveAll(List<MeterSheetRow> rows) async {
    final targets = [
      for (final row in rows)
        if (_check(row) case final c when c.dirty && c.error == null) (row, c),
    ];
    if (targets.isEmpty) return;
    setState(() => _saving = true);
    final repo = ref.read(billingRepositoryProvider);
    var ok = 0;
    for (final (row, c) in targets) {
      final d = _draft(row);
      try {
        await repo.saveMeterReading(
          roomId: row.roomId,
          type: widget.type,
          periodMonth: widget.period,
          value: c.end!,
          startValue: d.manual ? c.start : null,
          clearStart: !d.manual && row.cell(widget.type).manualStart != null,
        );
        d.saveError = null;
        d.frozen = false;
        ok++;
      } catch (error) {
        d.saveError = translateDbError(error);
        d.frozen = d.saveError!.contains('hóa đơn phát hành');
      }
    }
    ref.invalidate(meterSheetProvider(widget.period));
    ref.invalidate(meterReadingsProvider(widget.period));
    ref.invalidate(meterUsageProvider);
    if (!mounted) return;
    setState(() => _saving = false);
    final failed = targets.length - ok;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(failed == 0
            ? 'Đã lưu chỉ số ${widget.type.label.toLowerCase()} $ok phòng.'
            : 'Đã lưu $ok phòng, $failed phòng chưa lưu được — xem dòng báo đỏ.')));
  }

  Future<void> _unlock(MeterSheetRow row) async {
    final d = _draft(row);
    final check = _check(row);
    final saved = await showMeterCorrectionDialog(
      context,
      roomId: row.roomId,
      roomCode: row.roomCode,
      type: widget.type,
      period: widget.period,
      cell: row.cell(widget.type),
      initialStart: d.frozen ? check.start : null,
      initialEnd: d.frozen ? check.end : null,
    );
    if (saved && mounted) setState(() => d.reset(row.cell(widget.type)));
  }

  void _discard(List<MeterSheetRow> rows) => setState(() {
        for (final row in rows) {
          _draft(row).reset(row.cell(widget.type));
        }
      });

  @override
  Widget build(BuildContext context) {
    // Dữ liệu mới về (sau khi lưu/tải lại): đồng bộ những dòng không còn
    // thay đổi dở. Làm trong listener để không sửa ô nhập giữa lúc dựng.
    ref.listen(meterSheetProvider(widget.period), (_, next) {
      final rows = next.valueOrNull;
      if (rows == null) return;
      setState(() {
        for (final row in rows) {
          final d = _drafts[row.roomId];
          if (d != null && !_check(row).dirty && d.saveError == null) {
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
            return _buildSheet(context, rows);
          },
        );
  }

  Widget _buildSheet(BuildContext context, List<MeterSheetRow> rows) {
    final checks = {for (final r in rows) r.roomId: _check(r)};
    final recorded = rows
        .where((r) =>
            checks[r.roomId]!.end != null ||
            r.cell(widget.type).currentValue != null)
        .length;
    final missing = rows.where((r) => checks[r.roomId]!.end == null).toList();
    final problems =
        rows.where((r) => checks[r.roomId]!.error != null).toList();
    final dirty = rows.where((r) => checks[r.roomId]!.dirty).toList();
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
    final unit = widget.type.unit;
    final isOwner = ref.watch(isOwnerProvider);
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
                  onUnlock: isOwner &&
                          (row.locked || _draft(row).frozen) &&
                          row.cell(widget.type).currentValue != null
                      ? () => _unlock(row)
                      : null,
                  onChanged: () => setState(() {
                    _draft(row)
                      ..saveError = null
                      ..frozen = false;
                  }),
                  onNext: () {
                    if (next != null && !next.locked) {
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
                          '${dirty.any((r) => checks[r.roomId]!.error != null) ? ' · có dòng cần sửa' : ''}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      TextButton(
                          onPressed: _saving ? null : () => _discard(dirty),
                          child: const Text('Hoàn tác')),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        key: const ValueKey('meter-save-all'),
                        onPressed: _saving ? null : () => _saveAll(rows),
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
    this.onUnlock,
  });

  final MeterSheetRow row;
  final MeterType type;
  final _Draft draft;
  final _Check check;
  final int? rate;
  final VoidCallback onChanged;
  final VoidCallback onNext;

  /// Mở hộp thoại sửa chỉ số đã khóa; `null` khi không được phép.
  final VoidCallback? onUnlock;

  @override
  Widget build(BuildContext context) {
    final cell = row.cell(type);
    final muted = TextStyle(color: context.colors.textSecondary, fontSize: 12);
    final inputFormatters = [
      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
    ];
    final error = check.error;
    final saved = !check.dirty && cell.currentValue != null && error == null;
    final consumption = check.consumption;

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
      ],
    );

    final Widget start;
    if (draft.manual && !row.locked) {
      start = TextField(
        key: ValueKey('meter-start-${row.roomId}'),
        controller: draft.start,
        inputFormatters: inputFormatters,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) => onChanged(),
        decoration: InputDecoration(
          isDense: true,
          labelText: 'Số đầu',
          helperText:
              cell.previousValue == null ? 'Lần đầu ghi' : 'Thay đồng hồ',
          suffixIcon: cell.previousValue == null
              ? null
              : IconButton(
                  tooltip:
                      'Dùng số cuối ${_month(cell.previousPeriod!)} (${formatMeter(cell.previousValue)})',
                  icon: const Icon(AppIcons.undo, size: 18),
                  onPressed: () {
                    draft.manual = false;
                    draft.start.clear();
                    onChanged();
                  },
                ),
        ),
      );
    } else {
      start = Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Số đầu', style: muted),
              Text(formatMeter(check.start),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600)),
              Text(
                  cell.manualStart != null
                      ? 'Nhập tay'
                      : cell.previousPeriod == null
                          ? ''
                          : 'Cuối ${_month(cell.previousPeriod!)}',
                  style: muted),
            ],
          ),
        ),
        if (!row.locked)
          IconButton(
            tooltip: 'Sửa số đầu (thay đồng hồ)',
            icon: const Icon(AppIcons.edit, size: 16),
            onPressed: () {
              draft.manual = true;
              draft.start.text = formatMeter(cell.previousValue);
              onChanged();
            },
          ),
      ]);
    }

    final end = TextField(
      key: ValueKey('meter-end-${row.roomId}'),
      controller: draft.end,
      focusNode: draft.focus,
      enabled: !row.locked,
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
      ],
    );

    final unlock = onUnlock;
    final status = SizedBox(
      width: unlock == null ? 28 : 40,
      child: unlock != null
          ? IconButton(
              key: ValueKey('meter-unlock-${row.roomId}'),
              tooltip: 'Mở khóa để sửa chỉ số đã lập hóa đơn',
              visualDensity: VisualDensity.compact,
              icon: Icon(AppIcons.key, size: 20, color: context.colors.warning),
              onPressed: unlock,
            )
          : row.locked
              ? Tooltip(
                  message:
                      'Đã phát hành hóa đơn kỳ này — chỉ chủ trọ được mở khóa để sửa',
                  child: Icon(AppIcons.lock,
                      size: 18, color: context.colors.textSecondary))
              : error != null
                  ? Icon(AppIcons.error, size: 18, color: context.colors.danger)
                  : check.dirty
                      ? Tooltip(
                          message: 'Chưa lưu',
                          child: Icon(AppIcons.edit,
                              size: 18, color: context.colors.warning))
                      : saved
                          ? Tooltip(
                              message: 'Đã lưu',
                              child: Icon(AppIcons.checkCircle,
                                  size: 18, color: context.colors.success))
                          : const SizedBox.shrink(),
    );

    final border = error != null
        ? context.colors.danger
        : check.dirty
            ? context.colors.warning
            : context.colors.border;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      decoration: BoxDecoration(
        color: row.locked ? context.colors.neutralBg : context.colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: LayoutBuilder(builder: (context, box) {
        if (box.maxWidth >= 640) {
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 96, child: room),
            const SizedBox(width: 12),
            SizedBox(width: 170, child: start),
            const SizedBox(width: 12),
            SizedBox(width: 220, child: end),
            const Spacer(),
            SizedBox(width: 130, child: usage),
            const SizedBox(width: 8),
            Padding(padding: const EdgeInsets.only(top: 10), child: status),
          ]);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(child: room),
              usage,
              const SizedBox(width: 8),
              status,
            ]),
            const SizedBox(height: 10),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: start),
              const SizedBox(width: 12),
              Expanded(child: end),
            ]),
          ],
        );
      }),
    );
  }
}
