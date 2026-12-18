import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/user_error.dart';
import '../../application/payment_reminder_providers.dart';
import '../../domain/invoice.dart';

String _period(DateTime d) => '${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Hỏi lời nhắn (tùy chọn) rồi gửi nhắc nộp tiền vào tài khoản người thuê.
/// Trả về `true` khi đã gửi.
Future<bool> showSendPaymentReminderDialog(
  BuildContext context, {
  required InvoiceView invoice,
  String? recipient,
}) async {
  final sent = await showDialog<bool>(
    context: context,
    builder: (_) =>
        _SendPaymentReminderDialog(invoice: invoice, recipient: recipient),
  );
  if (sent == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Đã gửi nhắc nộp tiền phòng ${invoice.roomCode}. '
            'Người thuê sẽ thấy ngay khi mở ứng dụng.')));
  }
  return sent == true;
}

class _SendPaymentReminderDialog extends ConsumerStatefulWidget {
  const _SendPaymentReminderDialog({required this.invoice, this.recipient});

  final InvoiceView invoice;
  final String? recipient;

  @override
  ConsumerState<_SendPaymentReminderDialog> createState() =>
      _SendPaymentReminderDialogState();
}

class _SendPaymentReminderDialogState
    extends ConsumerState<_SendPaymentReminderDialog> {
  final _message = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref
          .read(paymentReminderRepositoryProvider)
          .send(invoiceId: widget.invoice.id, message: _message.text);
      ref.invalidate(paymentReminderStatusProvider);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() => _error = userErrorMessage(error,
            fallback: 'Chưa gửi được nhắc nộp tiền. Vui lòng thử lại.'));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final invoice = widget.invoice;
    final muted = TextStyle(color: context.colors.textSecondary, fontSize: 13);
    return AlertDialog(
      icon: const Icon(AppIcons.notificationsActive),
      title: Text('Nhắc nộp tiền phòng ${invoice.roomCode}'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                'Hóa đơn tháng ${_period(invoice.periodMonth)} · còn thiếu '
                '${formatCurrency(invoice.remaining)}',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(
                'Nhắc nhở được gửi thẳng vào tài khoản người thuê'
                '${widget.recipient == null ? '' : ' (${widget.recipient})'}. '
                'Khi đăng nhập, họ sẽ thấy hóa đơn và cách chuyển khoản ngay '
                'trên màn hình.',
                style: muted),
            const SizedBox(height: 16),
            TextField(
              controller: _message,
              maxLength: 500,
              maxLines: 3,
              minLines: 2,
              enabled: !_sending,
              decoration: const InputDecoration(
                labelText: 'Lời nhắn (không bắt buộc)',
                hintText: 'Ví dụ: Bạn nộp giúp trước ngày 10 nhé.',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 4),
              Text(_error!,
                  style: TextStyle(
                      color:
                          AppSemanticColor.danger.resolve(context).foreground)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: _sending ? null : () => Navigator.pop(context, false),
            child: const Text('Hủy')),
        FilledButton.icon(
          onPressed: _sending ? null : _send,
          icon: _sending
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(AppIcons.send, size: 17),
          label: const Text('Gửi nhắc'),
        ),
      ],
    );
  }
}
