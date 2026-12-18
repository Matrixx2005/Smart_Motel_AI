import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/user_error.dart';
import '../../application/billing_providers.dart';
import '../../application/payment_reminder_providers.dart';
import '../../domain/meter_correction.dart';
import '../../domain/meter_sheet.dart';
import '../../domain/meter_type.dart';

String _month(DateTime d) => 'T${d.month}/${d.year}';

double? _parse(String text) {
  final t = text.trim().replaceAll(' ', '').replaceAll(',', '.');
  if (t.isEmpty) return null;
  final v = double.tryParse(t);
  return v == null || v.isNaN || v < 0 ? null : v;
}

String _signed(int v) => v > 0
    ? '+${formatCurrency(v)}'
    : v < 0
        ? '−${formatCurrency(-v)}'
        : formatCurrency(0);

/// Làm mới mọi màn hình có thể hiển thị số liệu vừa sửa.
void refreshAfterMeterCorrection(WidgetRef ref) {
  ref.invalidate(meterSheetProvider);
  ref.invalidate(meterReadingsProvider);
  ref.invalidate(meterUsageProvider);
  ref.invalidate(meterCorrectionsProvider);
  ref.invalidate(invoicesForPeriodProvider);
  ref.invalidate(outstandingInvoicesProvider);
  ref.invalidate(dashboardStatsProvider);
  ref.invalidate(revenueSeriesProvider);
  ref.invalidate(paymentReminderStatusProvider);
}

/// Chủ trọ mở khóa chỉ số đã lập hóa đơn để sửa. Bước 1 nhập số mới và lý
/// do; bước 2 xem hóa đơn nào thay đổi bao nhiêu rồi mới xác nhận.
/// Trả về `true` khi đã lưu.
Future<bool> showMeterCorrectionDialog(
  BuildContext context, {
  required String roomId,
  required String roomCode,
  required MeterType type,
  required DateTime period,
  required MeterSheetCell cell,
  double? initialStart,
  double? initialEnd,
}) async {
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => MeterCorrectionDialog(
        roomId: roomId,
        roomCode: roomCode,
        type: type,
        period: period,
        cell: cell,
        initialStart: initialStart,
        initialEnd: initialEnd),
  );
  if (saved == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Đã sửa chỉ số ${type.label.toLowerCase()} phòng '
            '$roomCode ${_month(period)} và cập nhật hóa đơn.')));
  }
  return saved == true;
}

class MeterCorrectionDialog extends ConsumerStatefulWidget {
  const MeterCorrectionDialog({
    super.key,
    required this.roomId,
    required this.roomCode,
    required this.type,
    required this.period,
    required this.cell,
    this.initialStart,
    this.initialEnd,
  });

  final String roomId, roomCode;
  final double? initialStart, initialEnd;
  final MeterType type;
  final DateTime period;
  final MeterSheetCell cell;

  @override
  ConsumerState<MeterCorrectionDialog> createState() =>
      _MeterCorrectionDialogState();
}

class _MeterCorrectionDialogState extends ConsumerState<MeterCorrectionDialog> {
  static const _reasons = ['Ghi nhầm số', 'Đọc sai đồng hồ', 'Thay đồng hồ'];

  late final _start = TextEditingController(
      text: _text(widget.initialStart ?? widget.cell.start));
  late final _end = TextEditingController(
      text: _text(widget.initialEnd ?? widget.cell.currentValue));

  static String _text(double? v) => v == null ? '' : formatMeter(v);
  final _reason = TextEditingController();
  MeterCorrectionResult? _preview;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    _reason.dispose();
    super.dispose();
  }

  String? get _inputError {
    final start = _parse(_start.text), end = _parse(_end.text);
    if (_start.text.trim().isEmpty) return 'Cần nhập số đầu kỳ.';
    if (start == null) return 'Số đầu không hợp lệ.';
    if (end == null) return 'Số cuối không hợp lệ.';
    if (end < start) return 'Số cuối nhỏ hơn số đầu.';
    if (start == widget.cell.start && end == widget.cell.currentValue) {
      return 'Chỉ số chưa thay đổi.';
    }
    final reason = _reason.text.trim();
    if (reason.length < 3) return 'Cần ghi lý do sửa (ít nhất 3 ký tự).';
    if (reason.length > 300) return 'Lý do tối đa 300 ký tự.';
    return null;
  }

  Future<void> _run({required bool apply}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result =
          await ref.read(billingRepositoryProvider).correctMeterReading(
                roomId: widget.roomId,
                type: widget.type,
                periodMonth: widget.period,
                startValue: _parse(_start.text),
                endValue: _parse(_end.text)!,
                reason: _reason.text.trim(),
                apply: apply,
              );
      if (!mounted) return;
      if (apply) {
        refreshAfterMeterCorrection(ref);
        Navigator.of(context).pop(true);
        return;
      }
      setState(() {
        _preview = result;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = userErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    return AlertDialog(
      title: Row(children: [
        Icon(AppIcons.key, color: context.colors.warning),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
              'Sửa chỉ số ${widget.type.label.toLowerCase()} · '
              '${widget.roomCode} · ${_month(widget.period)}',
              style: const TextStyle(fontSize: 18)),
        ),
      ]),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: preview == null ? _form(context) : _impact(context, preview),
        ),
      ),
      actions: preview == null
          ? [
              TextButton(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  child: const Text('Hủy')),
              FilledButton.icon(
                key: const ValueKey('meter-correction-preview'),
                onPressed: _busy || _inputError != null
                    ? null
                    : () => _run(apply: false),
                icon: _busy ? const _Spinner() : const Icon(AppIcons.receipt),
                label: const Text('Xem ảnh hưởng'),
              ),
            ]
          : [
              TextButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                            _preview = null;
                            _error = null;
                          }),
                  child: const Text('Quay lại')),
              FilledButton.icon(
                key: const ValueKey('meter-correction-apply'),
                onPressed: _busy ? null : () => _run(apply: true),
                icon: _busy ? const _Spinner() : const Icon(AppIcons.save),
                label: const Text('Xác nhận sửa'),
              ),
            ],
    );
  }

  Widget _form(BuildContext context) {
    final cell = widget.cell;
    final unit = widget.type.unit;
    final muted = TextStyle(color: context.colors.textSecondary, fontSize: 12);
    final start = _parse(_start.text), end = _parse(_end.text);
    final chained = cell.previousValue != null && start == cell.previousValue;
    final formatters = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
    final inputError = _inputError;
    final history = ref.watch(
        meterCorrectionsProvider((roomId: widget.roomId, type: widget.type)));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Notice(
          color: context.colors.warning,
          background: context.colors.warningBg,
          text: 'Chỉ số này đã dùng để lập hóa đơn. Sau khi sửa, tiền '
              '${widget.type.label.toLowerCase()} của các hóa đơn liên quan '
              'được tính lại; khoản đã thu giữ nguyên.',
        ),
        const SizedBox(height: 14),
        Text(
            'Đang lưu: ${formatMeter(cell.start)} → '
            '${formatMeter(cell.currentValue)} $unit '
            '(${formatMeter(cell.consumption)} $unit)',
            style: muted),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: TextField(
              key: const ValueKey('meter-correction-start'),
              controller: _start,
              inputFormatters: formatters,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() => _error = null),
              decoration: InputDecoration(
                labelText: 'Số đầu',
                suffixText: unit,
                helperText: cell.previousPeriod == null
                    ? 'Lần đầu ghi'
                    : chained
                        ? 'Bằng số cuối ${_month(cell.previousPeriod!)}'
                        : 'Nhập tay (thay đồng hồ)',
                helperMaxLines: 2,
                suffixIcon: cell.previousValue == null || chained
                    ? null
                    : IconButton(
                        tooltip:
                            'Dùng số cuối ${_month(cell.previousPeriod!)} (${formatMeter(cell.previousValue)})',
                        icon: const Icon(AppIcons.undo, size: 18),
                        onPressed: () => setState(() =>
                            _start.text = formatMeter(cell.previousValue)),
                      ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              key: const ValueKey('meter-correction-end'),
              controller: _end,
              autofocus: true,
              inputFormatters: formatters,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() => _error = null),
              decoration: InputDecoration(
                labelText: 'Số cuối',
                suffixText: unit,
                helperText: start != null && end != null && end >= start
                    ? 'Tiêu thụ ${formatMeter(end - start)} $unit'
                    : ' ',
              ),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        TextField(
          key: const ValueKey('meter-correction-reason'),
          controller: _reason,
          maxLength: 300,
          onChanged: (_) => setState(() => _error = null),
          decoration: const InputDecoration(
              labelText: 'Lý do sửa',
              hintText: 'Ví dụ: ghi nhầm số cuối',
              counterText: ''),
        ),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final r in _reasons)
            ActionChip(
              label: Text(r),
              onPressed: () => setState(() {
                _reason.text = r;
                _error = null;
              }),
            ),
        ]),
        if (_error != null || (inputError != null && _touched)) ...[
          const SizedBox(height: 12),
          Text(_error ?? inputError!,
              style: TextStyle(color: context.colors.danger)),
        ],
        ...switch (history.valueOrNull) {
          final list? when list.isNotEmpty => [
              const SizedBox(height: 8),
              Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  leading: const Icon(AppIcons.historyEdu, size: 20),
                  title: Text('Lịch sử sửa (${list.length})',
                      style: const TextStyle(fontSize: 14)),
                  children: [
                    for (final h in list.take(10)) _HistoryRow(h, unit: unit),
                  ],
                ),
              ),
            ],
          _ => const [],
        },
      ],
    );
  }

  /// Chỉ hiện lỗi nhập khi người dùng đã bắt đầu sửa, tránh báo đỏ lúc mở.
  bool get _touched =>
      _reason.text.isNotEmpty ||
      _parse(_start.text) != widget.cell.start ||
      _parse(_end.text) != widget.cell.currentValue;

  Widget _impact(BuildContext context, MeterCorrectionResult p) {
    final unit = widget.type.unit;
    final muted = TextStyle(color: context.colors.textSecondary, fontSize: 12);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _CompareRow(
          label: 'Chỉ số',
          before: '${formatMeter(p.oldStart)} → ${formatMeter(p.oldEnd)}',
          after: '${formatMeter(p.newStart)} → ${formatMeter(p.newEnd)}',
        ),
        _CompareRow(
          label: 'Tiêu thụ',
          before: '${formatMeter(p.oldConsumption)} $unit',
          after: '${formatMeter(p.newConsumption)} $unit',
        ),
        const SizedBox(height: 16),
        Text(
            p.invoices.isEmpty
                ? 'Không có hóa đơn nào cần tính lại.'
                : 'Hóa đơn sẽ được tính lại',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        for (final inv in p.invoices)
          Container(
            key: ValueKey('meter-correction-invoice-${inv.invoiceId}'),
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
                    child: Text('Hóa đơn ${_month(inv.periodMonth)}',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  Text(_signed(inv.difference),
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: inv.difference > 0
                              ? context.colors.warning
                              : inv.difference < 0
                                  ? context.colors.success
                                  : context.colors.textSecondary)),
                ]),
                const SizedBox(height: 4),
                Text(
                    '${widget.type.label}: ${formatMeter(inv.oldQuantity)} → '
                    '${formatMeter(inv.newQuantity)} $unit × '
                    '${formatCurrency(inv.unitPrice)}',
                    style: muted),
                Text(
                    'Tổng: ${formatCurrency(inv.oldTotal)} → '
                    '${formatCurrency(inv.newTotal)}',
                    style: muted),
                Text(
                    'Đã thu ${formatCurrency(inv.paidAmount)} · '
                    'Còn phải thu ${formatCurrency(inv.remaining)}',
                    style: muted),
              ],
            ),
          ),
        if (p.invoices.isNotEmpty)
          Text('Người thuê sẽ thấy số tiền mới ngay trên hóa đơn của mình.',
              style: muted),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: context.colors.danger)),
        ],
      ],
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();
  @override
  Widget build(BuildContext context) => const SizedBox(
      width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2));
}

class _Notice extends StatelessWidget {
  const _Notice(
      {required this.color, required this.background, required this.text});
  final Color color, background;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: background, borderRadius: BorderRadius.circular(12)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(AppIcons.warningAmber, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        ]),
      );
}

class _CompareRow extends StatelessWidget {
  const _CompareRow(
      {required this.label, required this.before, required this.after});
  final String label, before, after;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          SizedBox(
              width: 72,
              child: Text(label,
                  style: TextStyle(color: context.colors.textSecondary))),
          Expanded(
            child: Text(before,
                style: TextStyle(
                    color: context.colors.textSecondary,
                    decoration: TextDecoration.lineThrough)),
          ),
          Icon(AppIcons.arrowForward,
              size: 16, color: context.colors.textSecondary),
          const SizedBox(width: 8),
          Expanded(
              child: Text(after,
                  style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
      );
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow(this.entry, {required this.unit});
  final MeterCorrectionEntry entry;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final at = entry.createdAt;
    final when = '${at.day.toString().padLeft(2, '0')}/'
        '${at.month.toString().padLeft(2, '0')}/${at.year} '
        '${at.hour.toString().padLeft(2, '0')}:'
        '${at.minute.toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            '${_month(entry.periodMonth)}: ${formatMeter(entry.oldStart)} → '
            '${formatMeter(entry.oldEnd)} thành ${formatMeter(entry.newStart)} → '
            '${formatMeter(entry.newEnd)} $unit',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        Text('${entry.reason} · ${entry.correctedBy} · $when',
            style:
                TextStyle(fontSize: 12, color: context.colors.textSecondary)),
      ]),
    );
  }
}
