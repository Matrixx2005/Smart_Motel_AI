import '../../../core/utils/money_input.dart';
import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../core/utils/operation_identity.dart';
import '../../../core/utils/user_error.dart';
import '../../../shared/widgets/workspace_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/db_error_translator.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../contract_amendments/presentation/contract_amendments_dialog.dart';
import '../../contract_templates/presentation/contract_print_action.dart';
import '../../contract_templates/presentation/contract_template_dialog.dart';
import '../../handover_reports/presentation/handover_reports_dialog.dart';
import '../../members/application/member_providers.dart';
import '../../properties/application/property_providers.dart';
import '../../rooms/application/room_providers.dart';
import '../../rooms/domain/room.dart';
import '../../services/presentation/widgets/contract_services_dialog.dart';
import '../application/contract_providers.dart';
import '../application/renewal_request_providers.dart';
import '../application/tenant_providers.dart';
import '../domain/contract.dart';
import '../domain/tenant.dart';
import '../domain/contract_expiry.dart';
import '../application/contract_expiry_providers.dart';
import 'widgets/contract_date_field.dart';
import 'widgets/contract_expiry_notice.dart';
import 'widgets/contract_signature_dialog.dart';
import 'widgets/deposit_dialog.dart';
import 'widgets/renew_contract_dialog.dart';
import 'widgets/remove_contract_tenants.dart';
import 'widgets/tenant_accounts_dialog.dart';
import 'widgets/assign_tenant_dialog.dart';
import 'widgets/occupant_editor.dart';
import '../domain/tenant_residence.dart';

final _dateFormat = DateFormat('dd/MM/yyyy');

/// Trang "Người thuê": 2 tab — danh sách người thuê (CRUD) và danh
/// sách hợp đồng (tạo hợp đồng mới / kết thúc hợp đồng).
class TenantsPage extends ConsumerWidget {
  const TenantsPage({super.key, this.initialTab = 0})
      : assert(initialTab >= 0 && initialTab < 2);

  final int initialTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final property = ref.watch(currentPropertyProvider);

    if (property == null) {
      return Scaffold(
        appBar: const WorkspaceAppBar(title: Text('Người thuê & hợp đồng')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Bạn cần tạo nhà trọ trước khi quản lý người thuê.'),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => context.go('/dashboard'),
                  child: const Text('Về trang tổng quan'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return DefaultTabController(
      length: 2,
      initialIndex: initialTab,
      child: const Scaffold(
        appBar: WorkspaceAppBar(
          title: Text('Người thuê & hợp đồng'),
          bottom: TabBar(
            tabs: [
              Tab(text: 'Người thuê'),
              Tab(text: 'Hợp đồng'),
            ],
          ),
        ),
        body: TabBarView(children: [_TenantsTab(), _ContractsTab()]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Tab 1: Người thuê
// ---------------------------------------------------------------------------

class _TenantsTab extends ConsumerWidget {
  const _TenantsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final property = ref.watch(currentPropertyProvider);
    final tenantsAsync = ref.watch(tenantsProvider);
    final canManage = ref.watch(canManageProvider);
    final contractsAsync = ref.watch(contractsProvider);
    final residence = tenantResidence(contractsAsync.valueOrNull);

    return Scaffold(
      floatingActionButton: canManage && property != null
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                  OutlinedButton.icon(
                      onPressed: () => showDialog(
                          context: context,
                          builder: (_) => const AssignTenantDialog()),
                      icon: const Icon(AppIcons.personSearch),
                      label: const Text('Gán hồ sơ chưa có nhà')),
                  const SizedBox(height: 8),
                  FloatingActionButton.extended(
                    onPressed: () => showDialog(
                      context: context,
                      builder: (_) =>
                          _TenantFormDialog(propertyId: property.id),
                    ),
                    icon: const Icon(AppIcons.personAddAlt1),
                    label: const Text('Thêm người thuê'),
                  )
                ])
          : null,
      body: tenantsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(userErrorMessage(error)),
          ),
        ),
        data: (tenants) {
          if (tenants.isEmpty) {
            return EmptyState(
              icon: AppIcons.person,
              title: 'Chưa có người thuê nào',
              message: canManage
                  ? 'Bấm "Thêm người thuê" để bắt đầu quản lý người thuê.'
                  : 'Chủ nhà trọ chưa thêm người thuê nào.',
              actionLabel: canManage ? 'Thêm người thuê' : null,
              onAction: canManage && property != null
                  ? () => showDialog(
                        context: context,
                        builder: (_) =>
                            _TenantFormDialog(propertyId: property.id),
                      )
                  : null,
            );
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('Họ tên')),
                  DataColumn(label: Text('Điện thoại')),
                  DataColumn(label: Text('Trạng thái')),
                  DataColumn(label: Text('Quê quán')),
                  DataColumn(label: Text('Ghi chú')),
                  DataColumn(label: Text('')),
                ],
                rows: tenants.map((tenant) {
                  return DataRow(
                    cells: [
                      DataCell(Text(tenant.fullName)),
                      DataCell(Text(tenant.phone ?? '—')),
                      DataCell(Text(contractsAsync.hasValue
                          ? residence.labelFor(tenant.id)
                          : '…')),
                      DataCell(Text(tenant.hometown ?? '—')),
                      DataCell(
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 200),
                          child: Text(
                            tenant.note ?? '—',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      DataCell(
                        canManage
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(AppIcons.edit),
                                    tooltip: 'Sửa',
                                    onPressed: () => showDialog(
                                      context: context,
                                      builder: (_) =>
                                          _TenantFormDialog(tenant: tenant),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(AppIcons.delete),
                                    tooltip: !contractsAsync.hasValue
                                        ? 'Đang kiểm tra hợp đồng…'
                                        : residence.isLiving(tenant.id)
                                            ? 'Đang ở trong hợp đồng hiệu lực. Hãy kết thúc hợp đồng trước khi xóa.'
                                            : 'Xóa',
                                    onPressed: !contractsAsync.hasValue ||
                                            residence.isLiving(tenant.id)
                                        ? null
                                        : () => _confirmDelete(
                                            context, ref, tenant),
                                  ),
                                ],
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Tenant tenant,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa người thuê?'),
        content: Text(
          'Xóa "${tenant.fullName}" khỏi danh sách? '
          'Nếu người này từng có trong một hợp đồng, lịch sử hợp đồng vẫn được giữ lại.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style:
                FilledButton.styleFrom(backgroundColor: context.colors.danger),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await ref.read(tenantRepositoryProvider).softDeleteTenant(tenant.id);
      ref.invalidate(tenantsProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Đã xóa người thuê.')));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is ContractValidationException
                  ? userErrorMessage(error)
                  : translateDbError(error),
            ),
          ),
        );
      }
    }
  }
}

class _TenantFormDialog extends ConsumerStatefulWidget {
  const _TenantFormDialog({this.tenant, this.propertyId});

  final String? propertyId;

  final Tenant? tenant;

  @override
  ConsumerState<_TenantFormDialog> createState() => _TenantFormDialogState();
}

class _TenantFormDialogState extends ConsumerState<_TenantFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _fullNameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _idLast4Ctrl;
  late final TextEditingController _hometownCtrl;
  late final TextEditingController _noteCtrl;
  bool _submitting = false;

  bool get _isEdit => widget.tenant != null;

  @override
  void initState() {
    super.initState();
    final t = widget.tenant;
    _fullNameCtrl = TextEditingController(text: t?.fullName ?? '');
    _phoneCtrl = TextEditingController(text: t?.phone ?? '');
    _idLast4Ctrl = TextEditingController(text: t?.idNumberLast4 ?? '');
    _hometownCtrl = TextEditingController(text: t?.hometown ?? '');
    _noteCtrl = TextEditingController(text: t?.note ?? '');
  }

  @override
  void dispose() {
    _fullNameCtrl.dispose();
    _phoneCtrl.dispose();
    _idLast4Ctrl.dispose();
    _hometownCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || !_formKey.currentState!.validate()) return;
    if (!_isEdit &&
        ref.read(currentPropertyProvider)?.id != widget.propertyId) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Nhà trọ đã thay đổi. Hãy mở lại biểu mẫu.'),
      ));
      return;
    }
    setState(() => _submitting = true);
    try {
      final repo = ref.read(tenantRepositoryProvider);
      if (_isEdit) {
        await repo.updateTenant(
          tenantId: widget.tenant!.id,
          fullName: _fullNameCtrl.text.trim(),
          phone: _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
          idNumberLast4: _idLast4Ctrl.text.trim().isEmpty
              ? null
              : _idLast4Ctrl.text.trim(),
          hometown: _hometownCtrl.text.trim().isEmpty
              ? null
              : _hometownCtrl.text.trim(),
          note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
        );
      } else {
        await repo.createTenant(
          propertyId: widget.propertyId!,
          fullName: _fullNameCtrl.text.trim(),
          phone: _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
          idNumberLast4: _idLast4Ctrl.text.trim().isEmpty
              ? null
              : _idLast4Ctrl.text.trim(),
          hometown: _hometownCtrl.text.trim().isEmpty
              ? null
              : _hometownCtrl.text.trim(),
          note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
        );
      }
      if (!mounted) return;
      ref.invalidate(tenantsProvider);
      Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              userErrorMessage(error,
                  fallback:
                      'Chưa lưu được hồ sơ người thuê. Kiểm tra kết nối và thử lại.'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_isEdit ? 'Sửa người thuê' : 'Thêm người thuê'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
              child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _fullNameCtrl,
                decoration: const InputDecoration(labelText: 'Họ và tên *'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Bắt buộc' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phoneCtrl,
                decoration: const InputDecoration(labelText: 'Số điện thoại'),
                keyboardType: TextInputType.phone,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _idLast4Ctrl,
                decoration: const InputDecoration(
                  labelText: '4 số cuối CCCD/CMND',
                  helperText:
                      'Chỉ lưu 4 số cuối để tra cứu nhanh, không lưu đầy đủ.',
                ),
                maxLength: 4,
                keyboardType: TextInputType.number,
                validator: (value) {
                  final last4 = value?.trim() ?? '';
                  if (last4.isNotEmpty &&
                      !RegExp(r'^[0-9]{4}$').hasMatch(last4)) {
                    return 'Nhập đúng 4 chữ số hoặc để trống.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _hometownCtrl,
                decoration: const InputDecoration(labelText: 'Quê quán'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _noteCtrl,
                decoration: const InputDecoration(labelText: 'Ghi chú'),
                maxLines: 2,
              ),
            ],
          )),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(_isEdit ? 'Lưu' : 'Thêm'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Tab 2: Hợp đồng
// ---------------------------------------------------------------------------

class _ContractsTab extends ConsumerWidget {
  const _ContractsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contractsAsync = ref.watch(contractsProvider);
    final renewals = ref.watch(renewalRequestsProvider).valueOrNull ??
        const <String, RenewalRequestInfo>{};
    final today = ref.watch(contractTodayProvider);
    final canManage = ref.watch(canManageProvider);
    final property = ref.watch(currentPropertyProvider);

    return Scaffold(
      floatingActionButton: canManage && property != null
          ? FloatingActionButton.extended(
              onPressed: () => showDialog(
                context: context,
                barrierDismissible: false,
                builder: (_) => _CreateContractDialog(propertyId: property.id),
              ),
              icon: const Icon(AppIcons.description),
              label: const Text('Tạo hợp đồng'),
            )
          : null,
      body: contractsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(userErrorMessage(error)),
          ),
        ),
        data: (contracts) {
          if (contracts.isEmpty) {
            return EmptyState(
              icon: AppIcons.description,
              title: 'Chưa có hợp đồng nào',
              message: canManage
                  ? 'Bấm "Tạo hợp đồng" để bắt đầu cho thuê phòng.'
                  : 'Chủ nhà trọ chưa tạo hợp đồng nào.',
              actionLabel: canManage ? 'Tạo hợp đồng' : null,
              onAction: canManage && property != null
                  ? () => showDialog(
                        context: context,
                        barrierDismissible: false,
                        builder: (_) =>
                            _CreateContractDialog(propertyId: property.id),
                      )
                  : null,
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            itemCount: contracts.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const ContractExpiryNotice(),
                    if (canManage && property != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: OutlinedButton.icon(
                            onPressed: () => showDialog(
                              context: context,
                              builder: (_) => ContractTemplateDialog(
                                  propertyId: property.id),
                            ),
                            icon: const Icon(AppIcons.article),
                            label: const Text('Mẫu hợp đồng'),
                          ),
                        ),
                      ),
                  ],
                );
              }
              final c = contracts[index - 1];
              final isActive = c.status == ContractStatus.active;
              final expiry = c.expiryOn(today);
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Phòng ${c.roomCode}',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          Chip(
                            label: Text(c.status.label),
                            backgroundColor: (isActive
                                    ? context.colors.success
                                    : context.colors.textSecondary)
                                .withValues(alpha: 0.15),
                            labelStyle: TextStyle(
                              fontFamily: AppTheme.fontFamily,
                              color: isActive
                                  ? context.colors.success
                                  : context.colors.neutral,
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                          if (expiry != null)
                            Chip(
                              label: Text(expiry.label),
                              backgroundColor: expiry.isOverdue
                                  ? context.colors.dangerBg
                                  : expiry.needsAttention
                                      ? context.colors.warningBg
                                      : context.colors.infoBg,
                              labelStyle: TextStyle(
                                fontFamily: AppTheme.fontFamily,
                                color: expiry.isOverdue
                                    ? context.colors.danger
                                    : expiry.needsAttention
                                        ? context.colors.warning
                                        : context.colors.info,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                          if (c.depositAmount > 0)
                            Chip(
                              label: Text(c.depositStatus.label),
                              backgroundColor: (c.depositStatus ==
                                          DepositStatus.refunded
                                      ? context.colors.success
                                      : c.depositStatus ==
                                              DepositStatus.partiallyRefunded
                                          ? context.colors.warning
                                          : context.colors.neutral)
                                  .withValues(alpha: 0.12),
                              labelStyle: TextStyle(
                                fontFamily: AppTheme.fontFamily,
                                color: c.depositStatus == DepositStatus.refunded
                                    ? context.colors.success
                                    : c.depositStatus ==
                                            DepositStatus.partiallyRefunded
                                        ? context.colors.warning
                                        : context.colors.neutral,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text('Người thuê: ${c.tenantNamesDisplay}'),
                      if (isActive && canManage && renewals[c.id] != null)
                        _RenewalRequestBanner(
                          request: renewals[c.id]!,
                          onApprove: () => _renew(context, ref, c,
                              requestId: renewals[c.id]!.id),
                          onDecline: () =>
                              _declineRenewal(context, ref, renewals[c.id]!.id),
                        ),
                      const SizedBox(height: 4),
                      Text(
                        'Từ ${_dateFormat.format(c.startDate)}'
                        '${c.endDate != null ? ' • Hạn hợp đồng: ${_dateFormat.format(c.endDate!)}' : ' • Không xác định thời hạn'}',
                      ),
                      if (c.endedAt != null)
                        Text(
                          'Đã kết thúc ngày ${_dateFormat.format(c.endedAt!)}',
                        ),
                      const SizedBox(height: 4),
                      Text(
                        'Tiền thuê: ${formatCurrency(c.monthlyRent)} / tháng'
                        '   •   Tiền cọc: ${formatCurrency(c.depositAmount)}',
                      ),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => showDialog(
                                context: context,
                                builder: (_) =>
                                    ContractSignatureDialog(contract: c),
                              ),
                              icon: Icon(
                                c.isFullySigned
                                    ? AppIcons.verified
                                    : AppIcons.draw,
                              ),
                              label: Text(
                                  c.isFullySigned ? 'Đã ký' : 'Ký hợp đồng'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => showDialog(
                                context: context,
                                builder: (_) =>
                                    ContractAmendmentsDialog(contract: c),
                              ),
                              icon: const Icon(AppIcons.historyEdu),
                              label: const Text('Phụ lục'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => showDialog(
                                context: context,
                                builder: (_) =>
                                    HandoverReportsDialog(contract: c),
                              ),
                              icon: const Icon(AppIcons.assignmentTurnedIn),
                              label: const Text('Biên bản bàn giao'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => printContract(context, ref, c),
                              icon: const Icon(AppIcons.print),
                              label: const Text('In hợp đồng'),
                            ),
                            if (canManage) ...[
                              if (isActive)
                                OutlinedButton.icon(
                                  onPressed: () => showDialog(
                                      context: context,
                                      builder: (_) => AddOccupantDialog(
                                          contract: c,
                                          propertyId: property?.id ?? '')),
                                  icon: const Icon(AppIcons.groupAdd),
                                  label: const Text('Thêm người ở'),
                                ),
                              if (isActive)
                                OutlinedButton.icon(
                                  onPressed: () => showDialog(
                                      context: context,
                                      builder: (_) =>
                                          TenantAccountsDialog(contract: c)),
                                  icon: const Icon(AppIcons.manageAccounts),
                                  label: const Text('Tài khoản người thuê'),
                                ),
                              OutlinedButton.icon(
                                onPressed: () => showDialog(
                                  context: context,
                                  builder: (_) =>
                                      ContractServicesDialog(contract: c),
                                ),
                                icon: const Icon(AppIcons.roomService),
                                label: const Text('Dịch vụ'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => showDialog(
                                  context: context,
                                  builder: (_) => DepositDialog(contract: c),
                                ),
                                icon: const Icon(AppIcons.savings),
                                label: const Text('Tiền cọc'),
                              ),
                              if (isActive) ...[
                                OutlinedButton.icon(
                                  onPressed: () => _renew(context, ref, c),
                                  icon: const Icon(AppIcons.eventRepeat),
                                  label: const Text('Gia hạn'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => _confirmEnd(context, ref, c),
                                  icon: const Icon(AppIcons.eventBusy),
                                  label: const Text('Kết thúc hợp đồng'),
                                ),
                              ],
                              if (!isActive && removableTenants(c).isNotEmpty)
                                OutlinedButton.icon(
                                  key: ValueKey('remove-tenants-${c.id}'),
                                  onPressed: () =>
                                      showRemoveContractTenantsDialog(
                                          context, ref, c),
                                  icon: const Icon(AppIcons.personRemove),
                                  label: const Text('Xóa người thuê'),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _renew(
      BuildContext context, WidgetRef ref, ContractView contract,
      {String? requestId}) async {
    final renewed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => RenewContractDialog(contract: contract),
    );
    if (renewed != true || !context.mounted) return;
    var message = 'Đã gia hạn hợp đồng.';
    if (requestId != null) {
      try {
        await resolveRenewalRequest(ref,
            requestId: requestId, approve: true, response: 'Đã gia hạn.');
      } catch (_) {
        message =
            'Đã gia hạn hợp đồng nhưng chưa đánh dấu được yêu cầu của người thuê là đã duyệt.';
      }
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _declineRenewal(
      BuildContext context, WidgetRef ref, String requestId) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Từ chối yêu cầu gia hạn?'),
        content: TextField(
          controller: reason,
          maxLength: 500,
          maxLines: 3,
          decoration: const InputDecoration(
              labelText: 'Lý do gửi người thuê (không bắt buộc)'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Hủy')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Từ chối')),
        ],
      ),
    );
    final text = reason.text.trim();
    reason.dispose();
    if (ok != true) return;
    try {
      await resolveRenewalRequest(ref,
          requestId: requestId,
          approve: false,
          response: text.isEmpty ? null : text);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(userErrorMessage(error,
                fallback: 'Chưa xử lý được yêu cầu. Hãy thử lại.'))));
      }
    }
  }

  Future<void> _confirmEnd(
    BuildContext context,
    WidgetRef ref,
    ContractView contract,
  ) async {
    final today = contractCalendarDay(DateTime.now());
    DateTime endDate =
        contract.startDate.isAfter(today) ? contract.startDate : today;
    final removable = removableTenants(contract);
    var toRemove = {for (final t in removable) t.tenantId};
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text('Kết thúc hợp đồng phòng ${contract.roomCode}?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Phòng sẽ tự chuyển về trạng thái "Trống". Mọi người đang ở sẽ được ghi ngày chuyển ra và thu hồi quyền đăng nhập vào hợp đồng này. Hồ sơ người thuê và hóa đơn vẫn được giữ.',
                ),
                const SizedBox(height: 16),
                InkWell(
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: endDate,
                      firstDate: contract.startDate,
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (picked != null) setState(() => endDate = picked);
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Ngày kết thúc',
                      border: OutlineInputBorder(),
                    ),
                    child: Text(_dateFormat.format(endDate)),
                  ),
                ),
                if (removable.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  TenantRemovalPicker(
                    tenants: removable,
                    selected: toRemove,
                    onChanged: (v) => setState(() => toRemove = v),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                  backgroundColor: context.colors.danger),
              child: const Text('Kết thúc hợp đồng'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;

    try {
      final cleaned = await ref
          .read(contractRepositoryProvider)
          .endContract(contractId: contract.id, endedAt: endDate);
      ref.invalidate(contractsProvider);
      ref.invalidate(roomsProvider);
      final removal =
          toRemove.isEmpty ? null : await removeTenants(ref, toRemove);
      if (context.mounted) {
        final removed = removal == null ? '' : removalSummary(removal);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text((cleaned
                    ? 'Đã kết thúc hợp đồng, ghi ngày chuyển ra và thu hồi quyền tài khoản của người thuê'
                    : 'Đã kết thúc hợp đồng. Chưa ghi được ngày chuyển ra hoặc thu hồi quyền cho một số người; họ vẫn bị chặn truy cập vì hợp đồng đã kết thúc') +
                (removed.isEmpty ? '.' : '; $removed.'))));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is ContractValidationException
                  ? userErrorMessage(error)
                  : translateDbError(error),
            ),
          ),
        );
      }
    }
  }
}

class _CreateContractDialog extends ConsumerStatefulWidget {
  const _CreateContractDialog({required this.propertyId});

  final String propertyId;

  @override
  ConsumerState<_CreateContractDialog> createState() =>
      _CreateContractDialogState();
}

class _CreateContractDialogState extends ConsumerState<_CreateContractDialog> {
  final _formKey = GlobalKey<FormState>();

  bool _useExistingTenant = true;
  String? _selectedTenantId;
  final _newTenantNameCtrl = TextEditingController();
  final _newTenantPhoneCtrl = TextEditingController();

  String? _selectedRoomId;
  final _operation = OperationIdentity();
  DateTime _startDate = DateTime.now();
  DateTime? _endDate;
  final _monthlyRentCtrl = TextEditingController();
  final _depositCtrl = TextEditingController();
  final _billingDayCtrl = TextEditingController();

  bool _submitting = false;
  final _occupants = <OccupantDraft>[];

  @override
  void dispose() {
    for (final d in _occupants) {
      d.dispose();
    }
    _newTenantNameCtrl.dispose();
    _newTenantPhoneCtrl.dispose();
    _monthlyRentCtrl.dispose();
    _depositCtrl.dispose();
    _billingDayCtrl.dispose();
    super.dispose();
  }

  void _onRoomSelected(Room? room) {
    setState(() {
      _selectedRoomId = room?.id;
      if (room != null) {
        _monthlyRentCtrl.text = formatMoneyInput(room.baseRent);
        if (_depositCtrl.text.isEmpty) {
          _depositCtrl.text = formatMoneyInput(room.baseRent);
        }
      }
    });
  }

  Future<void> _submit() async {
    if (_submitting ||
        ref.read(currentPropertyProvider)?.id != widget.propertyId) {
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    final roomId = _selectedRoomId;
    final rooms = ref.read(roomsProvider).valueOrNull;
    if (roomId == null ||
        rooms?.any((room) =>
                room.id == roomId && room.propertyId == widget.propertyId) !=
            true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng chọn phòng ở nhà trọ này.')),
      );
      return;
    }
    final tenantId = _useExistingTenant ? _selectedTenantId : null;
    if (_useExistingTenant &&
        ref
                .read(tenantsProvider)
                .valueOrNull
                ?.any((tenant) => tenant.id == tenantId) !=
            true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng chọn người thuê.')),
      );
      return;
    }
    final name = _useExistingTenant ? null : _newTenantNameCtrl.text.trim();
    final phone = _useExistingTenant ? null : _newTenantPhoneCtrl.text.trim();
    final rent = parseMoney(_monthlyRentCtrl.text)!;
    final deposit = parseMoney(_depositCtrl.text) ?? 0;
    final billingDay = int.tryParse(_billingDayCtrl.text.trim());
    final requestId = _operation.forPayload([
      widget.propertyId,
      roomId,
      tenantId,
      name,
      phone,
      _startDate.toIso8601String(),
      _endDate?.toIso8601String(),
      rent,
      deposit,
      billingDay,
    ]);
    setState(() => _submitting = true);
    try {
      final contractId =
          await ref.read(contractRepositoryProvider).saveContract(
                requestId: requestId,
                propertyId: widget.propertyId,
                roomId: roomId,
                tenantId: tenantId,
                newTenantName: name,
                newTenantPhone: phone,
                startDate: _startDate,
                endDate: _endDate,
                monthlyRent: rent,
                depositAmount: deposit,
                billingDay: billingDay,
              );
      // Thêm người ở cùng sau khi hợp đồng đã lưu. Hợp đồng không bị hủy nếu một
      // người thêm lỗi; chủ trọ được báo để thêm lại bằng nút "Thêm người ở".
      final failed = <String>[];
      final known = ref.read(tenantsProvider).valueOrNull ?? const <Tenant>[];
      for (final draft in _occupants) {
        try {
          await saveOccupant(ref,
              propertyId: widget.propertyId,
              contractId: contractId,
              movedInAt: _startDate,
              draft: draft,
              knownTenants: known);
        } catch (_) {
          failed
              .add(draft.useExisting ? 'một người đã chọn' : draft.displayName);
        }
      }
      if (!mounted) return;
      ref.invalidate(contractsProvider);
      ref.invalidate(roomsProvider);
      ref.invalidate(tenantsProvider);
      setState(() => _submitting = false);
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      if (failed.isNotEmpty) {
        messenger.showSnackBar(SnackBar(
            content: Text(
                'Đã tạo hợp đồng nhưng chưa thêm được: ${failed.join(', ')}. Hãy dùng nút "Thêm người ở" trên hợp đồng.')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(userErrorMessage(error,
              fallback: 'Chưa lưu được hợp đồng. Vui lòng thử lại.')),
        ));
      }
    } finally {
      if (mounted && _submitting) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(currentPropertyProvider)?.id != widget.propertyId) {
      return AlertDialog(
        title: const Text('Nhà trọ đã thay đổi'),
        content:
            const Text('Hãy mở lại biểu mẫu ở nhà trọ bạn muốn tạo hợp đồng.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Đóng'))
        ],
      );
    }
    final tenantsAsync = ref.watch(tenantsProvider);
    final roomsAsync = ref.watch(roomsProvider);

    return PopScope(
        canPop: !_submitting,
        child: AlertDialog(
          title: const Text('Tạo hợp đồng mới'),
          content: SizedBox(
            width: 460,
            child: Form(
              key: _formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Người thuê (đại diện) — người ở cùng thêm ở bên dưới',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: true, label: Text('Có sẵn')),
                        ButtonSegment(value: false, label: Text('Thêm mới')),
                      ],
                      selected: {_useExistingTenant},
                      onSelectionChanged: _submitting
                          ? null
                          : (s) => setState(() => _useExistingTenant = s.first),
                    ),
                    const SizedBox(height: 12),
                    if (_useExistingTenant)
                      tenantsAsync.when(
                        loading: () => const LinearProgressIndicator(),
                        error: (e, _) => Text(userErrorMessage(e)),
                        data: (tenants) {
                          if (tenants.isEmpty) {
                            return const Text(
                              'Chưa có người thuê nào — hãy chọn "Thêm mới" để tạo người thuê ngay khi tạo hợp đồng.',
                            );
                          }
                          return DropdownButtonFormField<String>(
                            key: ValueKey(
                                'tenant:$_selectedTenantId:${tenants.any((t) => t.id == _selectedTenantId)}'),
                            initialValue:
                                tenants.any((t) => t.id == _selectedTenantId)
                                    ? _selectedTenantId
                                    : null,
                            validator: (value) => value == null
                                ? 'Vui lòng chọn người thuê.'
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'Chọn người thuê *',
                            ),
                            items: tenants
                                .map(
                                  (t) => DropdownMenuItem(
                                    value: t.id,
                                    child: Text(t.fullName),
                                  ),
                                )
                                .toList(),
                            onChanged: _submitting
                                ? null
                                : (v) => setState(() => _selectedTenantId = v),
                          );
                        },
                      )
                    else ...[
                      TextFormField(
                        controller: _newTenantNameCtrl,
                        enabled: !_submitting,
                        decoration:
                            const InputDecoration(labelText: 'Họ và tên *'),
                        validator: (v) {
                          if (_useExistingTenant) return null;
                          return (v == null || v.trim().isEmpty)
                              ? 'Bắt buộc'
                              : null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _newTenantPhoneCtrl,
                        enabled: !_submitting,
                        decoration: const InputDecoration(
                          labelText: 'Số điện thoại',
                        ),
                        keyboardType: TextInputType.phone,
                      ),
                    ],
                    const SizedBox(height: 12),
                    OccupantEditor(
                      drafts: _occupants,
                      tenants: tenantsAsync.valueOrNull ?? const <Tenant>[],
                      excludedTenantIds: {
                        if (_useExistingTenant && _selectedTenantId != null)
                          _selectedTenantId!,
                      },
                      enabled: !_submitting,
                      onChanged: () => setState(() {}),
                    ),
                    const Divider(height: 32),
                    Text(
                      'Phòng & điều khoản',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    roomsAsync.when(
                      loading: () => const LinearProgressIndicator(),
                      error: (e, _) => Text(userErrorMessage(e)),
                      data: (rooms) {
                        final available = rooms
                            .where((r) =>
                                r.propertyId == widget.propertyId &&
                                (r.status == RoomStatus.available ||
                                    r.id == _selectedRoomId))
                            .toList();
                        if (available.isEmpty) {
                          return const Text(
                            'Không còn phòng trống nào để tạo hợp đồng.',
                          );
                        }
                        final selection =
                            available.any((r) => r.id == _selectedRoomId)
                                ? _selectedRoomId
                                : null;
                        return DropdownButtonFormField<String>(
                          key: ValueKey('room:$selection'),
                          initialValue: selection,
                          validator: (value) =>
                              value == null ? 'Vui lòng chọn phòng.' : null,
                          decoration: const InputDecoration(
                            labelText: 'Chọn phòng trống *',
                          ),
                          items: available
                              .map(
                                (r) => DropdownMenuItem(
                                    value: r.id, child: Text(r.code)),
                              )
                              .toList(),
                          onChanged: _submitting
                              ? null
                              : (id) => _onRoomSelected(available
                                  .where((room) => room.id == id)
                                  .firstOrNull),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      onTap: _submitting
                          ? null
                          : () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: _startDate,
                                firstDate: DateTime.now().subtract(
                                  const Duration(days: 365),
                                ),
                                lastDate: DateTime.now()
                                    .add(const Duration(days: 365)),
                              );
                              if (picked != null && mounted) {
                                setState(() => _startDate = picked);
                              }
                            },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Ngày bắt đầu',
                          border: OutlineInputBorder(),
                        ),
                        child: Text(_dateFormat.format(_startDate)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ContractDateField(
                      label: 'Ngày hết hạn (tùy chọn)',
                      value: _endDate,
                      firstDate: _startDate,
                      enabled: !_submitting,
                      allowClear: true,
                      onChanged: (value) => setState(() => _endDate = value),
                      validator: (value) =>
                          contractEndDateError(value, _startDate),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Để trống nếu hợp đồng không xác định thời hạn.',
                      style: TextStyle(
                          fontSize: 12, color: context.colors.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _monthlyRentCtrl,
                      inputFormatters: const [MoneyInputFormatter()],
                      enabled: !_submitting,
                      decoration: const InputDecoration(
                        labelText: 'Tiền thuê / tháng (đ) *',
                      ),
                      keyboardType: TextInputType.number,
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return 'Bắt buộc';
                        final amount = parseMoney(v);
                        if (amount == null || amount < 0) {
                          return 'Nhập số tiền từ 0 trở lên.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _depositCtrl,
                      inputFormatters: const [MoneyInputFormatter()],
                      enabled: !_submitting,
                      decoration:
                          const InputDecoration(labelText: 'Tiền cọc (đ)'),
                      keyboardType: TextInputType.number,
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        final amount = parseMoney(v);
                        if (amount == null || amount < 0) {
                          return 'Nhập số tiền từ 0 trở lên.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _billingDayCtrl,
                      enabled: !_submitting,
                      decoration: const InputDecoration(
                        labelText:
                            'Ngày chốt hóa đơn hàng tháng (1-28, không bắt buộc)',
                      ),
                      keyboardType: TextInputType.number,
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        final n = int.tryParse(v.trim());
                        if (n == null || n < 1 || n > 28) {
                          return 'Phải từ 1 đến 28';
                        }
                        return null;
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: _submitting ? null : () => Navigator.pop(context),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              child: _submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Tạo hợp đồng'),
            ),
          ],
        ));
  }
}

class _RenewalRequestBanner extends StatelessWidget {
  const _RenewalRequestBanner({
    required this.request,
    required this.onApprove,
    required this.onDecline,
  });

  final RenewalRequestInfo request;
  final VoidCallback onApprove;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: context.colors.warningBg,
          borderRadius: BorderRadius.circular(8),
          border:
              Border.all(color: context.colors.warning.withValues(alpha: .3)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              'Người thuê xin gia hạn thêm ${request.months} tháng'
              '${request.note == null ? '' : ': "${request.note}"'}',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            FilledButton(
                onPressed: onApprove, child: const Text('Duyệt và gia hạn')),
            OutlinedButton(onPressed: onDecline, child: const Text('Từ chối')),
          ]),
        ]),
      );
}
