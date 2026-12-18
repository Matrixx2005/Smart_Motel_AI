import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;
import '../../../core/theme/app_icons.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/workspace_motion.dart';
import '../../auth/application/auth_providers.dart';
import '../../billing/application/payment_reminder_providers.dart';
import '../../billing/domain/payment_reminder.dart';
import '../../chat/presentation/tenant_chat_hub.dart';
import '../../chat/application/chat_unread_providers.dart';
import '../../tenants/domain/contract.dart';
import '../domain/tenant_portal_data.dart';
import '../domain/tenant_invoice_timing.dart';
import '../domain/tenant_portal_extras.dart';
import 'widgets/tenant_portal_contract_summary.dart';
import 'widgets/tenant_portal_extra_sections.dart';
import 'widgets/tenant_portal_invoices_section.dart';
import 'widgets/tenant_portal_meter_readings_section.dart';
import 'widgets/tenant_portal_payment_history_section.dart';
import 'widgets/tenant_portal_property_info_card.dart';
import 'widgets/tenant_portal_push_subscribe_button.dart';
import 'widgets/tenant_portal_request_section.dart';
import 'widgets/tenant_portal_services_section.dart';
import 'widgets/tenant_invoice_dialog.dart';
import 'widgets/tenant_payment_reminder.dart';

class TenantWorkspace extends ConsumerStatefulWidget {
  const TenantWorkspace({
    super.key,
    required this.result,
    required this.extras,
    required this.contractId,
    required this.roomCode,
    required this.phone,
    required this.onRefresh,
    required this.onLinkEmail,
    required this.onSignOut,
    this.selector,
    this.error,
    this.extrasFailed = false,
    this.loading = false,
  });
  final TenantPortalResult? result;
  final TenantPortalExtras extras;
  final String? contractId;
  final String roomCode, phone;
  final Future<void> Function() onRefresh;
  final VoidCallback onLinkEmail, onSignOut;
  final Widget? selector;
  final String? error;
  final bool extrasFailed, loading;

  @override
  ConsumerState<TenantWorkspace> createState() => _TenantWorkspaceState();
}

class _TenantWorkspaceState extends ConsumerState<TenantWorkspace> {
  int _section = 0;
  final _visited = <int>{0};
  static const _labels = [
    'Trang chủ',
    'Hóa đơn',
    'Tin nhắn',
    'Hỗ trợ',
    'Cá nhân'
  ];
  static const _icons = [
    AppIcons.home,
    AppIcons.receiptLong,
    AppIcons.forum,
    AppIcons.homeRepairService,
    AppIcons.person,
  ];

  void _select(int index) => setState(() {
        _section = index;
        _visited.add(index);
      });

  /// Nhắc nhở đã bật lên kể từ lần đăng nhập này (widget được tạo lại theo
  /// tài khoản + hợp đồng), để không bật lại mỗi lần tải lại dữ liệu.
  final _announcedReminders = <String>{};
  List<TenantPaymentReminder> _reminders = const [];

  @override
  void didUpdateWidget(TenantWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Sau khi tải lại dữ liệu (ví dụ vừa gửi biên lai) lấy lại nhắc nhở.
    if (widget.contractId != null && widget.result != oldWidget.result) {
      ref.invalidate(tenantPaymentRemindersProvider(widget.contractId!));
    }
  }

  void _announce(List<TenantPaymentReminder> reminders) {
    final contractId = widget.contractId;
    final fresh =
        reminders.where((r) => !_announcedReminders.contains(r.id)).toList();
    if (contractId == null || fresh.isEmpty) return;
    _announcedReminders.addAll(fresh.map((r) => r.id));
    final unseen = reminders.where((r) => r.seenAt == null).map((r) => r.id);
    ref
        .read(paymentReminderRepositoryProvider)
        .markSeen(contractId, unseen.toList())
        .catchError((_) {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showReminders();
    });
  }

  void _showReminders() {
    final result = widget.result;
    if (result == null || _reminders.isEmpty) return;
    showDialog<void>(
      context: context,
      builder: (_) => TenantPaymentReminderDialog(
        reminders: _reminders,
        payment: widget.extras.payment,
        roomCode: widget.roomCode,
        contactPhone: result.property.contactPhone,
        onPay: _payReminder,
      ),
    );
  }

  Future<void> _payReminder(TenantPaymentReminder reminder) async {
    final result = widget.result;
    final invoice =
        result?.invoices.where((i) => i.id == reminder.invoiceId).firstOrNull;
    if (result == null || invoice == null) {
      _select(1);
      return;
    }
    final extras = widget.extras;
    await showDialog<void>(
      context: context,
      builder: (_) => TenantInvoiceDialog(
        invoice: invoice,
        initialBankTransfer: true,
        roomCode: widget.roomCode,
        propertyName: result.property.name,
        propertyAddress: result.property.address,
        tenantNames: (extras.occupants.isNotEmpty
                ? extras.occupants.map((o) => o.fullName)
                : result.tenants.map((t) => t.fullName))
            .join(', '),
        payment: extras.payment,
        occupantCount: extras.occupants.isEmpty ? 1 : extras.occupants.length,
        showReceipts: true,
      ),
    );
    if (mounted) await widget.onRefresh();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final user = ref.watch(currentUserProvider);
    final roomUnread = widget.contractId == null
        ? 0
        : ref.watch(contractChatUnreadProvider(widget.contractId!)).when(
              data: (count) => count,
              error: (_, __) => 0,
              loading: () => 0,
            );
    final groupUnread = widget.contractId == null
        ? 0
        : ref
            .watch(groupChatUnreadProvider(
                (propertyId: null, contractId: widget.contractId)))
            .when(
                data: (count) => count, error: (_, __) => 0, loading: () => 0);
    final unread = roomUnread + groupUnread;
    _reminders =
        widget.contractId == null || widget.result?.settings.showBilling != true
            ? const []
            : ref
                    .watch(tenantPaymentRemindersProvider(widget.contractId!))
                    .valueOrNull ??
                const [];
    _announce(_reminders);
    final body = Column(
      children: [
        if (widget.selector != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1000),
                child: widget.selector!),
          ),
        if (widget.contractId != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _section == 2 ? 'Trao đổi với chủ trọ' : _labels[_section],
                    style: theme.textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                if (wide)
                  Text('Phòng ${widget.roomCode}',
                      style: theme.textTheme.titleMedium),
              ],
            ),
          ),
        Expanded(
          child: widget.loading
              ? const Center(child: CircularProgressIndicator())
              : IndexedStack(
                  index: _section,
                  children: List.generate(5, (index) {
                    if (!_visited.contains(index)) {
                      return const SizedBox.shrink();
                    }
                    if (index == 2 && widget.contractId != null) {
                      return TenantChatHub(
                        key: ValueKey('chat/${user?.id}/${widget.contractId}'),
                        contractId: widget.contractId!,
                        active: _section == 2,
                      );
                    }
                    if (index == 4 && widget.result == null) {
                      return _scrollPage(index, [_account(user)]);
                    }
                    if (widget.result == null) return _unavailable();
                    return _scrollPage(index, _content(index, user));
                  }),
                ),
        ),
      ],
    );
    return Scaffold(
      body: Row(
        children: [
          if (wide)
            Container(
              width: 230,
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                border: Border(
                    right: BorderSide(color: theme.colorScheme.outlineVariant)),
              ),
              child: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 26, 24, 24),
                      child: Text(
                        widget.result?.property.name ?? 'Người thuê',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    for (var index = 0; index < _labels.length; index++)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        child: AnimatedContainer(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 200),
                          decoration: BoxDecoration(
                            color: _section == index
                                ? theme.colorScheme.primaryContainer
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: ListTile(
                            selected: _section == index,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                            leading: _navigationIcon(index, unread),
                            title: Text(_labels[index]),
                            onTap: () => _select(index),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          Expanded(child: body),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _section,
              onDestinationSelected: _select,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              destinations: List.generate(
                  _labels.length,
                  (index) => NavigationDestination(
                      icon: _navigationIcon(index, unread),
                      label: _labels[index])),
            ),
    );
  }

  Widget _navigationIcon(int index, int unread) => Badge(
        isLabelVisible: index == 2 && unread > 0,
        label: Text(unread > 99 ? '99+' : '$unread'),
        child: Icon(_icons[index]),
      );

  Widget _unavailable() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(AppIcons.home, size: 44),
              const SizedBox(height: 16),
              Text(
                widget.error ??
                    'Bạn chưa có phòng được cấp quyền. Liên hệ chủ trọ để kiểm tra hợp đồng.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                  onPressed: widget.onRefresh,
                  child: const Text('Thử tải lại')),
            ],
          ),
        ),
      );

  Widget _scrollPage(int index, List<Widget> sections) => RefreshIndicator(
        onRefresh: widget.onRefresh,
        child: ListView(
          key: PageStorageKey('tenant/${widget.contractId}/$index'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1000),
                child: WorkspacePageTransition(
                  path: 'tenant/$_section',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.extrasFailed && (index == 1 || index == 4))
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                    'Chưa tải được thông tin thanh toán, tài sản và gia hạn.'),
                                TextButton(
                                    onPressed: widget.onRefresh,
                                    child: const Text('Tải lại thông tin')),
                              ],
                            ),
                          ),
                        ),
                      for (final section in sections) ...[
                        section,
                        const SizedBox(height: 20),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );

  List<Widget> _content(int index, User? user) {
    final result = widget.result!;
    final extras = widget.extras;
    final showBilling = result.settings.showBilling;
    return switch (index) {
      0 => [
          if (_reminders.isNotEmpty)
            TenantPaymentReminderBanner(
                reminders: _reminders, onOpen: _showReminders),
          _overviewCards(),
          LayoutBuilder(builder: (context, constraints) {
            final actions = [
              _QuickAction(
                icon: AppIcons.forum,
                title: 'Nhắn tin chủ trọ',
                subtitle: 'Trao đổi về phòng và sinh hoạt',
                onTap: () => _select(2),
              ),
              _QuickAction(
                icon: AppIcons.homeRepairService,
                title: 'Gửi yêu cầu hỗ trợ',
                subtitle: 'Báo sự cố, đính kèm ảnh',
                onTap: () => _select(3),
              ),
            ];
            if (constraints.maxWidth < 560) {
              return Column(children: [
                actions[0],
                const SizedBox(height: 12),
                actions[1],
              ]);
            }
            return Row(children: [
              Expanded(child: actions[0]),
              const SizedBox(width: 16),
              Expanded(child: actions[1]),
            ]);
          }),
          TenantPortalAlerts(
            invoices: result.invoices,
            contract: result.contract,
            showBilling: showBilling,
            renewal: extras.renewal,
          ),
          TenantPortalPropertyInfoCard(property: result.property),
        ],
      1 => [
          if (_reminders.isNotEmpty)
            TenantPaymentReminderBanner(
                reminders: _reminders, onOpen: _showReminders),
          TenantPortalInvoicesSection(
            onChanged: widget.onRefresh,
            showTitle: false,
            invoices: result.invoices,
            showBilling: showBilling,
            roomCode: widget.roomCode,
            propertyName: result.property.name,
            propertyAddress: result.property.address,
            tenantNames: (extras.occupants.isNotEmpty
                    ? extras.occupants.map((o) => o.fullName)
                    : result.tenants.map((t) => t.fullName))
                .join(', '),
            payment: extras.payment,
            occupantCount:
                extras.occupants.isEmpty ? 1 : extras.occupants.length,
          ),
          TenantPortalPaymentHistorySection(
              payments: result.payments, showBilling: showBilling),
          TenantPortalMeterReadingsSection(
              readings: result.meterReadings,
              showBilling: showBilling,
              historyLimited: result.meterHistoryLimited),
          if (showBilling)
            TenantPortalConsumptionChart(readings: result.meterReadings),
          if (showBilling)
            TenantPortalPushSubscribeButton(contractId: result.contract.id),
        ],
      3 => [
          TenantPortalRequestSection(
            key: ValueKey('support/${result.contract.id}'),
            contractId: result.contract.id,
            roomCode: widget.roomCode,
            phone: widget.phone,
            allowSubmit: result.settings.allowRequests &&
                result.contract.status == ContractStatus.active,
          ),
        ],
      4 => [
          _account(user),
          TenantPortalContractSummary(
              contract: result.contract, tenants: result.tenants),
          TenantPortalContractActions(
              contract: result.contract,
              property: result.property,
              tenants: result.tenants,
              extras: extras),
          TenantPortalRenewalSection(
              contract: result.contract,
              renewal: extras.renewal,
              onChanged: () => widget.onRefresh()),
          TenantPortalRoomInfoSection(extras: extras, showBilling: showBilling),
          TenantPortalServicesSection(
              services: result.services, showBilling: showBilling),
        ],
      _ => [],
    };
  }

  Widget _account(User? user) => Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Tài khoản của bạn',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              if ((user?.phone ?? '').isNotEmpty)
                SelectableText('Số điện thoại  ${user?.phone}'),
              if ((user?.email ?? '').isNotEmpty) ...[
                const SizedBox(height: 8),
                SelectableText('Email  ${user?.email}'),
              ],
              const SizedBox(height: 16),
              Wrap(spacing: 12, runSpacing: 12, children: [
                if ((user?.email ?? '').isEmpty)
                  OutlinedButton.icon(
                      onPressed: widget.onLinkEmail,
                      icon: const Icon(AppIcons.alternateEmail),
                      label: const Text('Thêm email đăng nhập')),
                TextButton.icon(
                    onPressed: widget.onSignOut,
                    icon: const Icon(AppIcons.logout),
                    label: const Text('Đăng xuất')),
              ]),
            ],
          ),
        ),
      );

  Widget _overviewCards() => LayoutBuilder(
        builder: (context, constraints) {
          if (!widget.result!.settings.showBilling) return _welcome();
          if (constraints.maxWidth < 720) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _welcome(),
                const SizedBox(height: 20),
                _paymentSummary(),
              ],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 6, child: _welcome()),
                const SizedBox(width: 20),
                Expanded(flex: 5, child: _paymentSummary()),
              ],
            ),
          );
        },
      );

  Widget _welcome() {
    final result = widget.result!;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF123148), Color(0xFF205760)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(result.property.name,
              style: const TextStyle(
                  color: Color(0xFFCCECE8), fontSize: 16, height: 1.5)),
          const SizedBox(height: 12),
          Text('Phòng ${widget.roomCode}',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  height: 1.25)),
          if ((result.property.address ?? '').isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(result.property.address!,
                style: const TextStyle(
                    color: Color(0xFFDBEBF0), fontSize: 15, height: 1.6)),
          ],
          const SizedBox(height: 20),
          FilledButton.tonalIcon(
              onPressed: () => _select(4),
              icon: const Icon(AppIcons.article),
              label: const Text('Hợp đồng của tôi')),
        ],
      ),
    );
  }

  Widget _paymentSummary() {
    final invoices = widget.result!.invoices
        .where((invoice) => !{'draft', 'void'}.contains(invoice.status.dbValue))
        .toList()
      ..sort((a, b) => compareTenantInvoices(a, b, DateTime.now()));
    final invoice =
        invoices.where((invoice) => invoice.remaining > 0).firstOrNull ??
            invoices.firstOrNull;
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              invoice == null
                  ? 'Hóa đơn của bạn'
                  : 'Hóa đơn tháng ${invoice.periodMonth.month}/${invoice.periodMonth.year}',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Text(
              invoice == null
                  ? 'Chưa có hóa đơn'
                  : invoice.remaining <= 0
                      ? 'Đã thanh toán'
                      : formatCurrency(invoice.remaining),
              style: theme.textTheme.headlineMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            if (invoice != null && invoice.canPay) ...[
              const SizedBox(height: 8),
              Text(invoice.paymentTimingLabel(DateTime.now())),
            ],
            if (invoice?.dueDate != null) ...[
              const SizedBox(height: 8),
              Text(
                  'Hạn thanh toán ${DateFormat('dd/MM/yyyy').format(invoice!.dueDate!)}'),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
                onPressed: () => _select(1),
                icon: const Icon(AppIcons.receiptLong),
                label: const Text('Xem hóa đơn và thanh toán')),
          ],
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction(
      {required this.icon,
      required this.title,
      required this.subtitle,
      required this.onTap});
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => WorkspaceHover(
        child: Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 5),
                      Text(subtitle,
                          style: Theme.of(context).textTheme.bodyMedium),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(AppIcons.arrowForward, size: 20),
              ]),
            ),
          ),
        ),
      );
}
