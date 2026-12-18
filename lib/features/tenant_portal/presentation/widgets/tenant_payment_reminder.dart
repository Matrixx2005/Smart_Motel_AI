import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../billing/domain/payment_info.dart';
import '../../../billing/domain/payment_reminder.dart';

String _two(int v) => v.toString().padLeft(2, '0');
String _date(DateTime d) => '${_two(d.day)}/${_two(d.month)}/${d.year}';

/// Cùng định dạng kỳ với hóa đơn của người thuê, để nội dung chuyển khoản khớp.
String reminderPeriod(TenantPaymentReminder r) =>
    'Tháng ${r.periodMonth.month}/${r.periodMonth.year}';

/// Thông tin một hóa đơn được nhắc: kỳ, số tiền, hạn và lời nhắn của chủ trọ.
class TenantReminderInvoice extends StatelessWidget {
  const TenantReminderInvoice(
      {super.key, required this.reminder, this.onPay, this.now});

  final TenantPaymentReminder reminder;
  final VoidCallback? onPay;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final overdue = reminder.isOverdue(now ?? DateTime.now());
    final danger = AppSemanticColor.danger.resolve(context).foreground;
    final muted = TextStyle(color: context.colors.textSecondary, fontSize: 13);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
                child: Text('Hóa đơn ${reminderPeriod(reminder).toLowerCase()}',
                    style: const TextStyle(fontWeight: FontWeight.w700))),
            Text(formatCurrency(reminder.remaining),
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 4),
          Text(
              'Tổng ${formatCurrency(reminder.total)} · đã trả '
              '${formatCurrency(reminder.paidAmount)}',
              style: muted),
          Text(
              reminder.dueDate == null
                  ? 'Chưa có hạn thanh toán'
                  : '${overdue ? 'Đã quá hạn' : 'Hạn thanh toán'} '
                      '${_date(reminder.dueDate!)}',
              style: overdue
                  ? TextStyle(
                      color: danger, fontSize: 13, fontWeight: FontWeight.w600)
                  : muted),
          Text(
              'Chủ trọ nhắc lúc ${_two(reminder.createdAt.hour)}:'
              '${_two(reminder.createdAt.minute)} ${_date(reminder.createdAt)}',
              style: muted),
          if (reminder.message != null) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text('“${reminder.message}”',
                  style: const TextStyle(fontStyle: FontStyle.italic)),
            ),
          ],
          if (onPay != null) ...[
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: onPay,
              icon: const Icon(AppIcons.payments, size: 18),
              label: const Text('Thanh toán & gửi biên lai'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Cách chuyển tiền do chủ trọ cài: ngân hàng, số tài khoản, nội dung, mã QR.
class TenantPaymentMethods extends StatelessWidget {
  const TenantPaymentMethods({
    super.key,
    required this.payment,
    required this.roomCode,
    required this.period,
    this.contactPhone,
  });

  final PaymentInfo? payment;
  final String roomCode;
  final String period;
  final String? contactPhone;

  @override
  Widget build(BuildContext context) {
    final info = payment;
    final muted = TextStyle(color: context.colors.textSecondary, fontSize: 13);
    Widget row(String label, String value, {bool copy = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            SizedBox(width: 112, child: Text(label, style: muted)),
            Expanded(
                child: SelectableText(value,
                    style: const TextStyle(fontWeight: FontWeight.w600))),
            if (copy)
              IconButton(
                tooltip: 'Sao chép',
                visualDensity: VisualDensity.compact,
                icon: const Icon(AppIcons.copyAll, size: 18),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: value));
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      SnackBar(content: Text('Đã sao chép $label.')));
                },
              ),
          ]),
        );
    final content = info?.transferContent(roomCode: roomCode, period: period);
    final qr = info?.qrBytes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Phương thức thanh toán',
            style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        if (info == null || info.isEmpty)
          Text(
              'Chủ trọ chưa cài thông tin chuyển khoản. Bạn có thể trả tiền mặt '
              'trực tiếp${contactPhone == null ? '' : ' hoặc gọi $contactPhone'} '
              'để hỏi cách thanh toán.',
              style: muted)
        else ...[
          Text(
              'Chuyển khoản ngân hàng, hoặc trả tiền mặt trực tiếp cho chủ trọ.',
              style: muted),
          const SizedBox(height: 6),
          if (info.bankName != null) row('Ngân hàng', info.bankName!),
          if (info.accountNumber != null)
            row('Số tài khoản', info.accountNumber!, copy: true),
          if (info.accountHolder != null)
            row('Chủ tài khoản', info.accountHolder!),
          if (content != null) row('Nội dung CK', content, copy: true),
          if (qr != null) ...[
            const SizedBox(height: 8),
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(qr,
                    width: 168,
                    height: 168,
                    fit: BoxFit.contain,
                    semanticLabel: 'Mã QR chuyển khoản',
                    errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              ),
            ),
          ],
        ],
      ],
    );
  }
}

/// Hiện ngay khi người thuê mở ứng dụng mà còn hóa đơn được chủ trọ nhắc.
class TenantPaymentReminderDialog extends StatelessWidget {
  const TenantPaymentReminderDialog({
    super.key,
    required this.reminders,
    required this.payment,
    required this.roomCode,
    this.contactPhone,
    this.onPay,
  });

  final List<TenantPaymentReminder> reminders;
  final PaymentInfo? payment;
  final String roomCode;
  final String? contactPhone;
  final ValueChanged<TenantPaymentReminder>? onPay;

  @override
  Widget build(BuildContext context) {
    final total = reminders.fold<int>(0, (sum, r) => sum + r.remaining);
    final danger = AppSemanticColor.danger.resolve(context);
    return AlertDialog(
      icon: Icon(AppIcons.notificationsActive, color: danger.foreground),
      title: const Text('Bạn cần thanh toán hóa đơn'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  'Chủ trọ đã gửi nhắc nộp tiền phòng $roomCode. '
                  'Tổng cần thanh toán: ${formatCurrency(total)}.',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              for (final r in reminders) ...[
                const SizedBox(height: 12),
                TenantReminderInvoice(
                  reminder: r,
                  onPay: onPay == null
                      ? null
                      : () {
                          Navigator.pop(context);
                          onPay!(r);
                        },
                ),
              ],
              const Divider(height: 28),
              TenantPaymentMethods(
                payment: payment,
                roomCode: roomCode,
                period: reminderPeriod(reminders.first),
                contactPhone: contactPhone,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Để sau')),
      ],
    );
  }
}

/// Thẻ nhắc nộp tiền luôn nằm đầu trang chủ và mục Hóa đơn tới khi trả xong.
class TenantPaymentReminderBanner extends StatelessWidget {
  const TenantPaymentReminderBanner({
    super.key,
    required this.reminders,
    required this.onOpen,
  });

  final List<TenantPaymentReminder> reminders;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    if (reminders.isEmpty) return const SizedBox.shrink();
    final now = DateTime.now();
    final overdue = reminders.any((r) => r.isOverdue(now));
    final color = (overdue ? AppSemanticColor.danger : AppSemanticColor.warning)
        .resolve(context);
    final total = reminders.fold<int>(0, (sum, r) => sum + r.remaining);
    final periods = reminders.map((r) => reminderPeriod(r)).join(', ');
    return Card(
      key: const ValueKey('tenant-payment-reminder'),
      color: color.background,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Icon(AppIcons.notificationsActive, color: color.foreground),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Chủ trọ nhắc nộp tiền phòng',
                      style: TextStyle(
                          color: color.foreground,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text('$periods · cần thanh toán ${formatCurrency(total)}'),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(onPressed: onOpen, child: const Text('Xem & trả')),
          ]),
        ),
      ),
    );
  }
}
