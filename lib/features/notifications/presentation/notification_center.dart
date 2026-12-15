import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/utils/user_error.dart';
import '../../../shared/widgets/workspace_app_bar.dart';
import '../../auth/application/auth_providers.dart';
import '../../billing/application/billing_providers.dart';
import '../../billing/presentation/invoice_receipts_dialog.dart';
import '../../chat/presentation/chat_thread_page.dart';
import '../../members/application/member_providers.dart';
import '../../properties/application/property_providers.dart';
import '../../tenant_portal/application/tenant_portal_providers.dart';
import '../../tenant_portal/domain/tenant_portal_data.dart';
import '../../tenant_portal/presentation/widgets/tenant_invoice_dialog.dart';
import '../../tenant_portal/presentation/widgets/tenant_portal_contract_summary.dart';
import '../../tenant_portal/presentation/widgets/tenant_portal_extra_sections.dart';
import '../../tenant_requests/domain/tenant_request.dart';
import '../../tenant_requests/presentation/request_thread_dialog.dart';
import '../../tenants/application/contract_providers.dart';
import '../../tenants/presentation/widgets/renew_contract_dialog.dart';
import '../application/in_app_notification_providers.dart';

class NotificationBell extends ConsumerWidget {
  const NotificationBell({super.key, required this.scope});
  final NotificationScope scope;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(inAppNotificationsProvider(scope)).when(
        data: (feed) => feed.unreadCount,
        error: (_, __) => 0,
        loading: () => 0);
    return IconButton(
      tooltip: count > 0 ? 'Thông báo ($count chưa đọc)' : 'Thông báo',
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text(count > 99 ? '99+' : '$count'),
        child: const Icon(AppIcons.notificationsActive),
      ),
      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => NotificationCenter(scope: scope))),
    );
  }
}

class NotificationCenter extends ConsumerStatefulWidget {
  const NotificationCenter({super.key, required this.scope});
  final NotificationScope scope;
  @override
  ConsumerState<NotificationCenter> createState() => _NotificationCenterState();
}

class _NotificationCenterState extends ConsumerState<NotificationCenter> {
  bool _onlyUnread = false, _busy = false;
  Future<void> _refresh() async {
    ref.invalidate(inAppNotificationsProvider(widget.scope));
    await ref.read(inAppNotificationsProvider(widget.scope).future);
  }

  void _error(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
      userErrorMessage(error,
          fallback: 'Chưa thực hiện được. Vui lòng tải lại và thử lại.'),
    )));
  }

  Future<void> _markAll() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(inAppNotificationRepositoryProvider)
          .markRead(widget.scope);
      await _refresh();
    } catch (e) {
      _error(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(AppNotice notice) async {
    if (_busy) return;
    setState(() => _busy = true);
    final userId = ref.read(currentUserProvider)?.id;
    try {
      final repository = ref.read(inAppNotificationRepositoryProvider);
      final fresh = await repository.load(widget.scope);
      final item = fresh.items.where((n) => n.id == notice.id).firstOrNull;
      if (item == null) throw StateError('Unavailable');
      if (!mounted || userId != ref.read(currentUserProvider)?.id) return;
      await _showTarget(item);
      if (!mounted || userId != ref.read(currentUserProvider)?.id) return;
      // A current-state notification may disappear after handling its target.
      final latest = await repository.load(widget.scope);
      if (latest.items.any((n) => n.id == item.id)) {
        await repository.markRead(widget.scope, id: item.id);
      }
      if (mounted) await _refresh();
    } catch (e) {
      _error(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showTarget(AppNotice item) async {
    final userId = ref.read(currentUserProvider)?.id;
    final propertyId = widget.scope.propertyId;
    if (item.kind == 'group_chat') {
      await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => ChatThreadPage.group(
              groupId: item.targetId,
              title: item.payload['group_name'] as String? ?? 'Nhóm chung')));
      return;
    }
    if (item.kind == 'chat') {
      await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) =>
              ChatThreadPage(contractId: item.contractId, title: 'Tin nhắn')));
      return;
    }
    if (item.kind == 'request') {
      final role = propertyId == null
          ? null
          : await ref.read(memberRoleForPropertyProvider(propertyId).future);
      if (!mounted || userId != ref.read(currentUserProvider)?.id) return;
      await showDialog<void>(
          context: context,
          builder: (_) => RequestThreadDialog(
                requestId: item.targetId,
                title: item.payload['description'] as String? ?? item.body,
                status: TenantRequestStatus.fromDb(
                    item.payload['status'] as String? ?? 'new'),
                canPost: propertyId == null || (role?.canManage ?? false),
              ));
      return;
    }
    if (item.kind == 'contract' && propertyId != null) {
      final contracts =
          await ref.read(contractRepositoryProvider).fetchContracts(propertyId);
      final contract =
          contracts.where((c) => c.id == item.contractId).firstOrNull;
      final role =
          await ref.read(memberRoleForPropertyProvider(propertyId).future);
      if (contract == null) throw StateError('Unavailable');
      if (!mounted || userId != ref.read(currentUserProvider)?.id) return;
      if (role?.canManage ?? false) {
        await showDialog<bool>(
            context: context,
            builder: (_) => RenewContractDialog(contract: contract));
      } else {
        await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
                  title: Text(item.title),
                  content: Text(item.body),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Đóng'))
                  ],
                ));
      }
      return;
    }
    if (propertyId != null) {
      final invoices = await ref.read(billingRepositoryProvider).fetchInvoices(
            propertyId: propertyId,
            periodMonth:
                DateTime.tryParse(item.payload['period'] as String? ?? ''),
          );
      final invoice = invoices.where((i) => i.id == item.targetId).firstOrNull;
      if (invoice == null) throw StateError('Unavailable');
      if (!mounted || userId != ref.read(currentUserProvider)?.id) return;
      if (item.kind == 'receipt') {
        await showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (_) => InvoiceReceiptsDialog(
                invoiceId: invoice.id,
                remaining: invoice.remaining,
                manage: true));
      } else {
        final property = ref.read(currentPropertyProvider);
        await showDialog<void>(
            context: context,
            builder: (_) => TenantInvoiceDialog(
                  invoice: TenantPortalInvoice(
                    id: invoice.id,
                    periodMonth: invoice.periodMonth,
                    issueDate: invoice.issueDate,
                    dueDate: invoice.dueDate,
                    subtotal: invoice.subtotal,
                    previousBalance: invoice.previousBalance,
                    total: invoice.total,
                    paidAmount: invoice.paidAmount,
                    status: invoice.status,
                    items: invoice.items
                        .map((i) => TenantPortalInvoiceItem(
                            itemType: i.itemType,
                            description: i.description,
                            quantity: i.quantity,
                            unitPrice: i.unitPrice,
                            amount: i.amount))
                        .toList(),
                  ),
                  roomCode: invoice.roomCode,
                  propertyName: property?.name ?? 'Hóa đơn',
                ));
      }
      return;
    }
    final portal = ref.read(tenantPortalRepositoryProvider);
    final result = await portal.lookupContract(item.contractId);
    if (result == null) throw StateError('Unavailable');
    if (item.kind == 'contract') {
      final extras = await portal.extras(item.contractId);
      if (!mounted || userId != ref.read(currentUserProvider)?.id) return;
      await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
                title: const Text('Hợp đồng của bạn'),
                content: SizedBox(
                    width: 460,
                    child: SingleChildScrollView(
                        child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TenantPortalContractSummary(
                            contract: result.contract, tenants: result.tenants),
                        TenantPortalRenewalSection(
                            contract: result.contract,
                            renewal: extras.renewal,
                            onChanged: () => ref.invalidate(
                                inAppNotificationsProvider(widget.scope))),
                      ],
                    ))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Đóng'))
                ],
              ));
      return;
    }
    if (!result.settings.showBilling) {
      throw StateError('Unavailable');
    }
    final invoice =
        result.invoices.where((i) => i.id == item.targetId).firstOrNull;
    if (invoice == null) throw StateError('Unavailable');
    if (item.kind == 'receipt') {
      if (!mounted || userId != ref.read(currentUserProvider)?.id) return;
      await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => InvoiceReceiptsDialog(
              invoiceId: invoice.id, remaining: invoice.remaining));
    } else {
      final extras = await portal.extras(item.contractId);
      if (!mounted || userId != ref.read(currentUserProvider)?.id) return;
      await showDialog<void>(
          context: context,
          builder: (_) => TenantInvoiceDialog(
                invoice: invoice,
                roomCode: result.contract.roomCode,
                propertyName: result.property.name,
                payment: extras.payment,
                showReceipts: true,
              ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final feed = ref.watch(inAppNotificationsProvider(widget.scope));
    return Scaffold(
      appBar: WorkspaceAppBar(
        title: const Text('Thông báo'),
        automaticallyImplyLeading: true,
        actions: [
          IconButton(
            tooltip: 'Tải lại thông báo',
            icon: const Icon(AppIcons.refresh),
            onPressed: _busy
                ? null
                : () =>
                    ref.invalidate(inAppNotificationsProvider(widget.scope)),
          )
        ],
      ),
      body: Column(children: [
        Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceChip(
                    label: const Text('Tất cả'),
                    selected: !_onlyUnread,
                    onSelected: (_) => setState(() => _onlyUnread = false)),
                ChoiceChip(
                    label: const Text('Chưa đọc'),
                    selected: _onlyUnread,
                    onSelected: (_) => setState(() => _onlyUnread = true)),
                TextButton(
                    onPressed: _busy ? null : _markAll,
                    child: const Text('Đánh dấu tất cả đã đọc')),
              ],
            )),
        if (_busy) const LinearProgressIndicator(),
        Expanded(
            child: feed.when(
          skipLoadingOnRefresh: false,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Chưa tải được thông báo. Vui lòng thử lại.'),
            TextButton(
                onPressed: () =>
                    ref.invalidate(inAppNotificationsProvider(widget.scope)),
                child: const Text('Tải lại')),
          ])),
          data: (data) {
            final items =
                data.items.where((n) => !_onlyUnread || !n.isRead).toList();
            return RefreshIndicator(
              onRefresh: () async {
                try {
                  await _refresh();
                } catch (e) {
                  _error(e);
                }
              },
              child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  children: [
                    Text('${data.unreadCount} thông báo chưa đọc',
                        style: Theme.of(context).textTheme.titleMedium),
                    const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                            'Các cập nhật và việc cần xử lý hiện tại. Hiển thị tối đa 100 mục, ưu tiên chưa đọc.')),
                    if (items.isEmpty)
                      const Padding(
                          padding: EdgeInsets.all(32),
                          child: Text('Không có thông báo nào.',
                              textAlign: TextAlign.center)),
                    for (final item in items)
                      Card(
                          child: ListTile(
                        key: ValueKey(item.id),
                        leading: Icon(
                            item.isRead
                                ? AppIcons.checkCircle
                                : AppIcons.notificationsActive,
                            color: item.isRead
                                ? null
                                : Theme.of(context).colorScheme.primary),
                        title: Text(item.title,
                            style: TextStyle(
                                fontWeight: item.isRead
                                    ? FontWeight.normal
                                    : FontWeight.bold)),
                        subtitle: Text(
                            '${item.body}\n${DateFormat('dd/MM/yyyy HH:mm').format(item.createdAt)}'),
                        isThreeLine: true,
                        onTap: _busy ? null : () => _open(item),
                        trailing: !item.isRead
                            ? IconButton(
                                tooltip: 'Đánh dấu đã đọc',
                                icon: const Icon(AppIcons.check),
                                onPressed: _busy
                                    ? null
                                    : () async {
                                        setState(() => _busy = true);
                                        try {
                                          await ref
                                              .read(
                                                  inAppNotificationRepositoryProvider)
                                              .markRead(widget.scope,
                                                  id: item.id);
                                          await _refresh();
                                        } catch (e) {
                                          _error(e);
                                        } finally {
                                          if (mounted) {
                                            setState(() => _busy = false);
                                          }
                                        }
                                      })
                            : null,
                      )),
                  ]),
            );
          },
        )),
      ]),
    );
  }
}
