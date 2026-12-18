import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../shared/widgets/status_chip.dart';
import '../../../billing/application/payment_reminder_providers.dart';
import '../../../billing/domain/payment_reminder.dart';
import '../../../billing/presentation/widgets/send_payment_reminder_dialog.dart';
import '../../../members/application/member_providers.dart';
import '../../application/room_snapshot_providers.dart';
import '../../domain/room_snapshot.dart';

AppSemanticColor roomPaymentColor(RoomPaymentState state) => switch (state) {
      RoomPaymentState.overdue => AppSemanticColor.danger,
      RoomPaymentState.unpaid => AppSemanticColor.warning,
      RoomPaymentState.paid => AppSemanticColor.success,
      RoomPaymentState.notBilled => AppSemanticColor.info,
      RoomPaymentState.noContract => AppSemanticColor.neutral,
    };

String formatShortDateTime(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.hour)}:${two(d.minute)} ${two(d.day)}/${two(d.month)}';
}

/// Mô tả lần nhắc gần nhất, ví dụ "Đã nhắc 2 lần · 09:15 18/12 · đã xem".
String reminderLabel(PaymentReminderStatus status) =>
    'Đã nhắc${status.count > 1 ? ' ${status.count} lần' : ''} · '
    '${formatShortDateTime(status.lastSentAt)} · '
    '${status.seen ? 'người thuê đã xem' : 'người thuê chưa xem'}';

/// Tình trạng thuê và thu tiền của phòng đang chọn trên sơ đồ 3D: đã thanh
/// toán chưa, số người ở, tiền thuê hằng tháng và nút gửi nhắc nộp tiền.
class RoomStatusSummary extends ConsumerWidget {
  const RoomStatusSummary({super.key, required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted = TextStyle(color: context.colors.textSecondary, fontSize: 12);
    return ref.watch(roomSnapshotProvider(roomId)).when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: LinearProgressIndicator(),
          ),
          error: (_, __) =>
              Text('Chưa tải được tình trạng thu tiền.', style: muted),
          data: (snapshot) {
            if (snapshot == null) return const SizedBox.shrink();
            final reminders =
                ref.watch(paymentReminderStatusProvider).valueOrNull ??
                    const {};
            final canManage = ref.watch(canManageProvider);
            final color = roomPaymentColor(snapshot.state).resolve(context);
            final first = snapshot.unpaid.firstOrNull;
            final reminder = first == null ? null : reminders[first.id];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Line(
                    icon: AppIcons.group,
                    text: snapshot.contract == null
                        ? 'Chưa có người ở'
                        : '${snapshot.occupants.length} người đang ở'),
                if (snapshot.representative case final rep?)
                  _Line(
                      icon: AppIcons.person,
                      text: rep.phone == null
                          ? rep.fullName
                          : '${rep.fullName} · ${rep.phone}'),
                if (snapshot.contract != null &&
                    snapshot.monthlyRent != snapshot.room.baseRent)
                  _Line(
                      icon: AppIcons.description,
                      text:
                          'Theo hợp đồng: ${formatCurrency(snapshot.monthlyRent)}/tháng'),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: color.background,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('TIỀN PHÒNG',
                          style:
                              muted.copyWith(fontSize: 10, letterSpacing: 1.1)),
                      const SizedBox(height: 4),
                      Text(snapshot.state.label,
                          style: TextStyle(
                              color: color.foreground,
                              fontWeight: FontWeight.w700)),
                      if (snapshot.unpaid.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                            'Còn thiếu ${formatCurrency(snapshot.unpaidTotal)}'
                            '${snapshot.unpaid.length > 1 ? ' · ${snapshot.unpaid.length} hóa đơn' : ''}',
                            style: const TextStyle(fontSize: 13)),
                      ] else if (snapshot.state == RoomPaymentState.paid &&
                          snapshot.currentInvoice != null) ...[
                        const SizedBox(height: 2),
                        Text(
                            'Tháng ${snapshot.currentInvoice!.periodMonth.month}: '
                            '${formatCurrency(snapshot.currentInvoice!.total)}',
                            style: const TextStyle(fontSize: 13)),
                      ],
                      if (reminder != null) ...[
                        const SizedBox(height: 6),
                        Text(reminderLabel(reminder), style: muted),
                      ],
                    ],
                  ),
                ),
                if (canManage && first != null) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const ValueKey('send-payment-reminder'),
                    onPressed: () => showSendPaymentReminderDialog(context,
                        invoice: first,
                        recipient: snapshot.representative?.fullName),
                    icon: const Icon(AppIcons.notificationsActive, size: 17),
                    label: Text(reminder == null
                        ? 'Gửi nhắc nộp tiền'
                        : 'Nhắc lại nộp tiền'),
                  ),
                ],
              ],
            );
          },
        );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 7),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 16, color: context.colors.textSecondary),
          const SizedBox(width: 8),
          Expanded(
              child: Text(text,
                  style: TextStyle(color: context.colors.textSecondary))),
        ]),
      );
}

/// Chip trạng thái thu tiền dùng ở trang chi tiết phòng.
class RoomPaymentChip extends StatelessWidget {
  const RoomPaymentChip({super.key, required this.state});
  final RoomPaymentState state;

  @override
  Widget build(BuildContext context) =>
      StatusChip(label: state.label, color: roomPaymentColor(state));
}
