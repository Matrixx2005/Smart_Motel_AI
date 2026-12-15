import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../../core/utils/user_error.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/push/push_subscription_helper.dart';
import '../../../../core/push/vapid_public_key.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../notifications/application/debt_notification_providers.dart';
import '../../../properties/application/property_providers.dart';
import '../../application/billing_providers.dart';
import '../../domain/invoice.dart';

/// Nhắc thanh toán tự động — hiện ngay trên Dashboard danh sách phòng
/// CHƯA nộp tiền (hóa đơn còn ở trạng thái `issued`/`partially_paid`/
/// `overdue`, không giới hạn theo kỳ — dùng lại đúng
/// [outstandingInvoicesProvider] đã có ở trang "Điện nước & Hóa đơn" →
/// tab "Công nợ", để một nguồn dữ liệu duy nhất, không tính lại).
///
/// Giữ đơn giản theo đúng yêu cầu: không gửi thông báo/email, chỉ hiện
/// trực quan ngay khi chủ trọ mở app — tự biết phòng nào chưa nộp,
/// phòng nào đã quá hạn, để nhắc người thuê.
class PaymentReminderNotice extends ConsumerWidget {
  const PaymentReminderNotice({super.key, this.onOpen});

  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(outstandingInvoicesProvider).when(
          loading: () => const LinearProgressIndicator(),
          error: (_, __) => Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  const Text('Không tải được danh sách hóa đơn chưa thu.'),
                  TextButton(
                    onPressed: () =>
                        ref.invalidate(outstandingInvoicesProvider),
                    child: const Text('Thử lại'),
                  ),
                ],
              ),
            ),
          ),
          data: (invoices) {
            if (invoices.isEmpty) {
              return Card(
                color: AppSemanticColor.success.resolve(context).background,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Icon(AppIcons.checkCircle,
                          color: AppSemanticColor.success
                              .resolve(context)
                              .foreground),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                            'Mọi phòng đã nộp tiền đủ — không còn hóa đơn nào chưa thu.'),
                      ),
                    ],
                  ),
                ),
              );
            }

            final now = DateTime.now();
            final overdue = invoices
                .where((inv) =>
                    inv.status == InvoiceStatus.overdue ||
                    (inv.dueDate != null && inv.dueDate!.isBefore(now)))
                .length;
            final totalRemaining =
                invoices.fold<int>(0, (sum, inv) => sum + inv.remaining);
            final color = overdue > 0
                ? AppSemanticColor.danger
                : AppSemanticColor.warning;
            final preview = invoices.take(5).toList();

            return Card(
              color: color.resolve(context).background,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(AppIcons.notificationsActive,
                            color: color.resolve(context).foreground),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Nhắc thu tiền phòng',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${invoices.length} phòng chưa nộp đủ tiền'
                      '${overdue > 0 ? ' • $overdue phòng đã quá hạn' : ''}'
                      ' • Tổng còn thiếu ${formatCurrency(totalRemaining)}.',
                    ),
                    const SizedBox(height: 10),
                    ...preview.map((inv) {
                      final isOverdue = inv.status == InvoiceStatus.overdue ||
                          (inv.dueDate != null && inv.dueDate!.isBefore(now));
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Icon(
                              isOverdue ? AppIcons.error : AppIcons.schedule,
                              size: 16,
                              color: isOverdue
                                  ? AppSemanticColor.danger
                                      .resolve(context)
                                      .foreground
                                  : AppSemanticColor.warning
                                      .resolve(context)
                                      .foreground,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Phòng ${inv.roomCode} — còn thiếu ${formatCurrency(inv.remaining)}'
                                '${isOverdue ? ' (quá hạn)' : ''}',
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    if (invoices.length > preview.length)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'và ${invoices.length - preview.length} phòng khác...',
                          style: TextStyle(color: context.colors.textSecondary),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (onOpen != null)
                          OutlinedButton.icon(
                            onPressed: onOpen,
                            icon: const Icon(AppIcons.receiptLong),
                            label: const Text('Mở trang Hóa đơn → Công nợ'),
                          ),
                        const _SendDebtSmsButton(),
                        const _SubscribePushButton(),
                        const _SendDebtPushButton(),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
  }
}

/// Nút "Gửi SMS nhắc nợ" — gọi Edge Function `send-debt-sms`
/// (`DebtNotificationRepository.sendDebtSms`), gửi SMS THẬT qua
/// eSMS.vn tới SĐT đại diện của từng hợp đồng còn nợ. Tách riêng
/// thành widget có state để chỉ nút này loading khi đang gửi, không
/// phải toàn bộ banner.
///
/// LƯU Ý: đây là SMS THẬT, TỐN PHÍ theo tin của eSMS.vn — hỏi xác
/// nhận trước khi gửi, và chỉ hoạt động sau khi đã deploy Edge
/// Function + cấu hình ESMS_API_KEY/ESMS_SECRET_KEY (xem README mục 34).
class _SendDebtSmsButton extends ConsumerStatefulWidget {
  const _SendDebtSmsButton();

  @override
  ConsumerState<_SendDebtSmsButton> createState() => _SendDebtSmsButtonState();
}

class _SendDebtSmsButtonState extends ConsumerState<_SendDebtSmsButton> {
  bool _sending = false;

  Future<void> _send() async {
    final property = ref.read(currentPropertyProvider);
    if (property == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Gửi SMS nhắc nợ?'),
        content: const Text(
          'Sẽ gửi SMS THẬT (tốn phí theo tin của eSMS.vn) tới số điện thoại '
          'đại diện của mỗi phòng còn nợ. Bạn chắc chắn muốn gửi?',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Hủy')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Gửi')),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _sending = true);
    try {
      final result = await ref
          .read(debtNotificationRepositoryProvider)
          .sendDebtSms(property.id);
      if (!mounted) return;
      final sent = result['sent'] ?? 0;
      final failed = result['failed'] ?? 0;
      final skipped = result['skipped_no_phone'] ?? 0;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          'Đã gửi $sent SMS thành công'
          '${failed > 0 ? ', $failed thất bại' : ''}'
          '${skipped > 0 ? ', $skipped phòng không có SĐT' : ''}.',
        ),
      ));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
            userErrorMessage(error,
                fallback: 'Chưa gửi được tin nhắn. Vui lòng thử lại sau.'),
          ),
        ));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: _sending ? null : _send,
      icon: _sending
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(AppIcons.sms),
      label: const Text('Gửi SMS nhắc nợ'),
    );
  }
}

/// Nút "Bật thông báo trình duyệt" cho CHỦ TRỌ/QUẢN LÝ — xin quyền +
/// đăng ký Web Push của trình duyệt hiện tại (qua
/// `subscribePush`/`push_subscription_helper.dart`), rồi lưu vào
/// `push_subscriptions` (cột `property_id`). Chỉ cần bấm 1 lần/trình
/// duyệt — bấm lại không lỗi (RPC/upsert tự ghi đè).
class _SubscribePushButton extends ConsumerStatefulWidget {
  const _SubscribePushButton();

  @override
  ConsumerState<_SubscribePushButton> createState() =>
      _SubscribePushButtonState();
}

class _SubscribePushButtonState extends ConsumerState<_SubscribePushButton> {
  bool _loading = false;

  Future<void> _subscribe() async {
    if (!pushSupported) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'Thông báo trình duyệt chỉ hỗ trợ trên bản web ở phiên bản này.'),
      ));
      return;
    }
    final property = ref.read(currentPropertyProvider);
    if (property == null) return;

    setState(() => _loading = true);
    try {
      final info = await subscribePush(vapidPublicKey);
      await ref
          .read(pushSubscriptionRepositoryProvider)
          .subscribeForProperty(propertyId: property.id, info: info);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Đã bật thông báo trình duyệt cho trình duyệt này.'),
        ));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(userErrorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: _loading ? null : _subscribe,
      icon: _loading
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(AppIcons.notifications),
      label: const Text('Bật thông báo trình duyệt'),
    );
  }
}

/// Nút "Gửi thông báo nhắc nợ" qua Web Push — miễn phí (khác SMS),
/// nên không cần hỏi xác nhận trước khi gửi.
class _SendDebtPushButton extends ConsumerStatefulWidget {
  const _SendDebtPushButton();

  @override
  ConsumerState<_SendDebtPushButton> createState() =>
      _SendDebtPushButtonState();
}

class _SendDebtPushButtonState extends ConsumerState<_SendDebtPushButton> {
  bool _sending = false;

  Future<void> _send() async {
    final property = ref.read(currentPropertyProvider);
    if (property == null) return;

    setState(() => _sending = true);
    try {
      final result = await ref
          .read(debtNotificationRepositoryProvider)
          .sendDebtPush(property.id);
      if (!mounted) return;
      final sent = result['sent'] ?? 0;
      final failed = result['failed'] ?? 0;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            'Đã gửi $sent thông báo${failed > 0 ? ', $failed thất bại' : ''}.'),
      ));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
            userErrorMessage(error,
                fallback: 'Chưa gửi được thông báo. Vui lòng thử lại sau.'),
          ),
        ));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: _sending ? null : _send,
      icon: _sending
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(AppIcons.campaign),
      label: const Text('Gửi thông báo nhắc nợ'),
    );
  }
}
