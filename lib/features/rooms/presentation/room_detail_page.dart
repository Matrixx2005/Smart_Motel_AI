import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../../shared/widgets/workspace_app_bar.dart';
import '../../billing/application/billing_providers.dart';
import '../../billing/application/payment_reminder_providers.dart';
import '../../billing/domain/invoice.dart';
import '../../billing/presentation/widgets/send_payment_reminder_dialog.dart';
import '../../members/application/member_providers.dart';
import '../../properties/application/property_providers.dart';
import '../../tenant_requests/presentation/request_thread_dialog.dart';
import '../../tenant_requests/presentation/widgets/request_status_widgets.dart';
import '../../tenants/application/contract_providers.dart';
import '../application/room_providers.dart';
import '../application/room_snapshot_providers.dart';
import '../domain/room.dart';
import '../domain/room_snapshot.dart';
import 'widgets/room_photos_dialog.dart';
import 'widgets/room_status_summary.dart';

String _date(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
String _period(DateTime d) => '${d.month.toString().padLeft(2, '0')}/${d.year}';

AppSemanticColor _roomColor(RoomStatus status) => switch (status) {
      RoomStatus.available => AppSemanticColor.success,
      RoomStatus.occupied => AppSemanticColor.info,
      RoomStatus.maintenance => AppSemanticColor.warning,
    };

/// Chi tiết một phòng: thông tin phòng, người đang ở, các khoản chưa thanh
/// toán (kèm nhắc nộp tiền) và yêu cầu hỗ trợ của phòng.
class RoomDetailPage extends ConsumerWidget {
  const RoomDetailPage({super.key, required this.roomId});

  final String roomId;

  void _refresh(WidgetRef ref) {
    ref.invalidate(roomsProvider);
    ref.invalidate(contractsProvider);
    ref.invalidate(outstandingInvoicesProvider);
    ref.invalidate(invoicesForPeriodProvider);
    ref.invalidate(paymentReminderStatusProvider);
    ref.invalidate(roomRequestsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(roomSnapshotProvider(roomId));
    final code = snapshot.valueOrNull?.room.code;
    return Scaffold(
      appBar: WorkspaceAppBar(
        title: Text(code == null ? 'Chi tiết phòng' : 'Phòng $code'),
        actions: [
          IconButton(
              tooltip: 'Quay lại sơ đồ phòng',
              onPressed: () => context.go(
                  Uri(path: '/rooms', queryParameters: {'room': roomId})
                      .toString()),
              icon: const Icon(AppIcons.viewInAr)),
          IconButton(
              tooltip: 'Tải lại',
              onPressed: () => _refresh(ref),
              icon: const Icon(AppIcons.refresh)),
        ],
      ),
      body: snapshot.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => EmptyState(
            icon: AppIcons.cloudOff,
            title: 'Chưa tải được thông tin phòng',
            message: 'Kiểm tra kết nối rồi thử lại.',
            actionLabel: 'Tải lại',
            onAction: () => _refresh(ref)),
        data: (snapshot) => snapshot == null
            ? EmptyState(
                icon: AppIcons.searchOff,
                title: 'Không tìm thấy phòng',
                message: 'Phòng có thể đã bị xóa hoặc thuộc nhà trọ khác.',
                actionLabel: 'Về danh sách phòng',
                onAction: () => context.go('/rooms'))
            : _RoomDetailBody(snapshot: snapshot),
      ),
    );
  }
}

class _RoomDetailBody extends ConsumerWidget {
  const _RoomDetailBody({required this.snapshot});
  final RoomSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 980;
        final pad = box.maxWidth < 600 ? 16.0 : 28.0;
        final left = [
          _RoomInfoCard(snapshot: snapshot),
          _OccupantsCard(snapshot: snapshot),
        ];
        final right = [
          _UnpaidCard(snapshot: snapshot),
          _RequestsCard(snapshot: snapshot),
        ];
        Widget column(List<Widget> cards) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final card in cards) ...[card, const SizedBox(height: 16)]
              ],
            );
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(pad, 8, pad, 32),
          child: wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 5, child: column(left)),
                  const SizedBox(width: 16),
                  Expanded(flex: 6, child: column(right)),
                ])
              : column([...right.take(1), ...left, ...right.skip(1)]),
        );
      });
}

class _Section extends StatelessWidget {
  const _Section(
      {required this.icon,
      required this.title,
      required this.child,
      this.trailing});
  final IconData icon;
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(icon, size: 20, color: context.colors.primary),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(title,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700))),
                if (trailing != null) trailing!,
              ]),
              const SizedBox(height: 16),
              child,
            ],
          ),
        ),
      );
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
              width: 132,
              child: Text(label,
                  style: TextStyle(color: context.colors.textSecondary))),
          Expanded(
              child: Text(value,
                  style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      );
}

class _RoomInfoCard extends ConsumerWidget {
  const _RoomInfoCard({required this.snapshot});
  final RoomSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final room = snapshot.room;
    return _Section(
      icon: AppIcons.meetingRoom,
      title: 'Thông tin phòng',
      trailing: TextButton.icon(
          onPressed: () => showDialog<void>(
              context: context, builder: (_) => RoomPhotosDialog(room: room)),
          icon: const Icon(AppIcons.photoLibrary, size: 17),
          label: const Text('Ảnh phòng')),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            StatusChip(
                label: room.status.label, color: _roomColor(room.status)),
            RoomPaymentChip(state: snapshot.state),
          ]),
          const SizedBox(height: 12),
          _Fact('Tầng', room.floor == null ? 'Chưa ghi' : 'Tầng ${room.floor}'),
          _Fact(
              'Diện tích',
              room.areaM2 == null
                  ? 'Chưa ghi'
                  : '${room.areaM2!.toStringAsFixed(1)} m²'),
          _Fact('Giá niêm yết', '${formatCurrency(room.baseRent)} / tháng'),
          if (snapshot.contract != null)
            _Fact('Tiền thuê hợp đồng',
                '${formatCurrency(snapshot.monthlyRent)} / tháng'),
          _Fact('Số người ở', '${snapshot.occupants.length} người'),
          if (room.amenities.isNotEmpty)
            _Fact('Tiện nghi', room.amenities.join(' · ')),
          if ((room.notes ?? '').trim().isNotEmpty)
            _Fact('Ghi chú', room.notes!.trim()),
        ],
      ),
    );
  }
}

class _OccupantsCard extends StatelessWidget {
  const _OccupantsCard({required this.snapshot});
  final RoomSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final contract = snapshot.contract;
    return _Section(
      icon: AppIcons.group,
      title: 'Người thuê & hợp đồng',
      trailing: TextButton(
          onPressed: () => context.go('/tenants?tab=contracts'),
          child: Text(contract == null ? 'Tạo hợp đồng' : 'Mở hợp đồng')),
      child: contract == null
          ? Text('Phòng chưa có hợp đồng đang hiệu lực.',
              style: TextStyle(color: context.colors.textSecondary))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final t in snapshot.occupants)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: Icon(
                        t.isRepresentative
                            ? AppIcons.verified
                            : AppIcons.person,
                        size: 20),
                    title: Text(t.fullName),
                    subtitle: Text([
                      if (t.isRepresentative) 'Đại diện hợp đồng',
                      if ((t.phone ?? '').isNotEmpty) t.phone!,
                    ].join(' · ')),
                  ),
                if (snapshot.occupants.isEmpty)
                  Text('Hợp đồng chưa có người ở.',
                      style: TextStyle(color: context.colors.textSecondary)),
                const Divider(height: 24),
                _Fact(
                    'Thời hạn',
                    '${_date(contract.startDate)} → '
                        '${contract.endDate == null ? 'không thời hạn' : _date(contract.endDate!)}'),
                _Fact('Tiền cọc',
                    '${formatCurrency(contract.depositAmount)} · ${contract.depositStatus.label}'),
                if (contract.billingDay != null)
                  _Fact('Ngày chốt tiền',
                      'Ngày ${contract.billingDay} hằng tháng'),
              ],
            ),
    );
  }
}

class _UnpaidCard extends ConsumerWidget {
  const _UnpaidCard({required this.snapshot});
  final RoomSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canManage = ref.watch(canManageProvider);
    final reminders =
        ref.watch(paymentReminderStatusProvider).valueOrNull ?? const {};
    final now = DateTime.now();
    final color = roomPaymentColor(snapshot.state).resolve(context);
    return _Section(
      icon: AppIcons.receiptLong,
      title: 'Khoản chưa thanh toán',
      trailing: TextButton(
          onPressed: () => context.go('/billing'),
          child: const Text('Mở hóa đơn')),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: color.background,
                borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Icon(
                  snapshot.unpaid.isEmpty
                      ? AppIcons.checkCircle
                      : AppIcons.warningAmber,
                  color: color.foreground),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  snapshot.unpaid.isEmpty
                      ? snapshot.state.label
                      : 'Còn thiếu ${formatCurrency(snapshot.unpaidTotal)} '
                          '(${snapshot.unpaid.length} hóa đơn)',
                  style: TextStyle(
                      color: color.foreground, fontWeight: FontWeight.w700),
                ),
              ),
            ]),
          ),
          for (final invoice in snapshot.unpaid) ...[
            const SizedBox(height: 12),
            _UnpaidInvoiceTile(
              invoice: invoice,
              overdue: RoomSnapshot.isOverdue(invoice, now),
              reminderText: reminders[invoice.id] == null
                  ? 'Chưa gửi nhắc'
                  : reminderLabel(reminders[invoice.id]!),
              onRemind: canManage
                  ? () => showSendPaymentReminderDialog(context,
                      invoice: invoice,
                      recipient: snapshot.representative?.fullName)
                  : null,
            ),
          ],
        ],
      ),
    );
  }
}

class _UnpaidInvoiceTile extends StatelessWidget {
  const _UnpaidInvoiceTile({
    required this.invoice,
    required this.overdue,
    required this.reminderText,
    this.onRemind,
  });
  final InvoiceView invoice;
  final bool overdue;
  final String reminderText;
  final VoidCallback? onRemind;

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: context.colors.textSecondary, fontSize: 12);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 220, maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(spacing: 8, runSpacing: 4, children: [
                  Text('Tháng ${_period(invoice.periodMonth)}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  StatusChip(
                      label: overdue ? 'Quá hạn' : invoice.status.label,
                      color: overdue
                          ? AppSemanticColor.danger
                          : AppSemanticColor.warning),
                ]),
                const SizedBox(height: 6),
                Text(
                    'Tổng ${formatCurrency(invoice.total)} · đã trả '
                    '${formatCurrency(invoice.paidAmount)} · còn '
                    '${formatCurrency(invoice.remaining)}',
                    style: const TextStyle(fontSize: 13)),
                Text(
                    invoice.dueDate == null
                        ? 'Chưa đặt hạn thanh toán'
                        : 'Hạn thanh toán ${_date(invoice.dueDate!)}',
                    style: muted),
                Text(reminderText, style: muted),
              ],
            ),
          ),
          if (onRemind != null)
            OutlinedButton.icon(
              onPressed: onRemind,
              icon: const Icon(AppIcons.notificationsActive, size: 17),
              label: const Text('Gửi nhắc nộp tiền'),
            ),
        ],
      ),
    );
  }
}

class _RequestsCard extends ConsumerWidget {
  const _RequestsCard({required this.snapshot});
  final RoomSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final property = ref.watch(currentPropertyProvider);
    final canManage = ref.watch(canManageProvider);
    final muted = TextStyle(color: context.colors.textSecondary);
    return _Section(
      icon: AppIcons.supportAgent,
      title: 'Yêu cầu hỗ trợ',
      trailing: TextButton(
          onPressed: () => context.go('/tenant-requests'),
          child: const Text('Tất cả yêu cầu')),
      child: property == null
          ? const SizedBox.shrink()
          : ref
              .watch(roomRequestsProvider(
                  (propertyId: property.id, roomCode: snapshot.room.code)))
              .when(
                loading: () => const LinearProgressIndicator(),
                error: (_, __) =>
                    Text('Chưa tải được yêu cầu hỗ trợ.', style: muted),
                data: (requests) {
                  if (requests.isEmpty) {
                    return Text('Phòng chưa gửi yêu cầu hỗ trợ nào.',
                        style: muted);
                  }
                  return Column(children: [
                    for (final r in requests.take(8))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(AppIcons.homeRepairService),
                        title: Text(r.description,
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                            '${r.category.label} · ${_date(r.createdAt)}'
                            '${(r.senderName ?? '').isEmpty ? '' : ' · ${r.senderName}'}'),
                        trailing: RequestStatusChip(status: r.status),
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (_) => RequestThreadDialog(
                            requestId: r.id,
                            title: r.description,
                            status: r.status,
                            canPost: canManage,
                          ),
                        ),
                      ),
                  ]);
                },
              ),
    );
  }
}
