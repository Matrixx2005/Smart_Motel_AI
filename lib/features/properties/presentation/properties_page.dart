import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../core/utils/user_error.dart';
import '../../../shared/widgets/workspace_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../contract_templates/application/contract_template_providers.dart';
import '../../members/application/member_providers.dart';
import '../../members/domain/property_member.dart';
import '../../services/application/service_providers.dart';
import '../application/multi_property_providers.dart';
import '../application/property_providers.dart';
import '../domain/property.dart';
import '../domain/property_summary.dart';

/// Trang "Nhà trọ": danh sách TẤT CẢ nhà trọ người dùng đang là thành
/// viên (owner/manager/staff) — chuyển đổi nhà trọ đang làm việc, thêm
/// nhà trọ mới, tổng hợp số liệu nhiều nhà trọ, và sao chép cấu hình
/// (dịch vụ + mẫu hợp đồng) giữa các nhà trọ. Đây là nơi hiện thực hóa
/// "Vận hành nhiều nhà trọ" — các trang khác (Phòng, Hóa đơn...) chỉ
/// biết một nhà trọ "đang chọn" duy nhất (`currentPropertyProvider`),
/// trang này là nơi đổi nó.
class PropertiesPage extends ConsumerWidget {
  const PropertiesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final propertiesAsync = ref.watch(myPropertiesProvider);
    final selectedId = ref.watch(currentPropertyProvider)?.id;

    return Scaffold(
      appBar: WorkspaceAppBar(
        title: const Text('Nhà trọ'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton.icon(
              onPressed: () => showDialog(
                context: context,
                builder: (_) => const _CreatePropertyDialog(),
              ),
              icon: const Icon(AppIcons.add),
              label: const Text('Thêm nhà trọ'),
            ),
          ),
        ],
      ),
      body: propertiesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text(userErrorMessage(error))),
        data: (properties) {
          if (properties.isEmpty) {
            return EmptyState(
              icon: AppIcons.apartment,
              title: 'Chưa có nhà trọ nào',
              actionLabel: 'Thêm nhà trọ',
              onAction: () => showDialog(
                context: context,
                builder: (_) => const _CreatePropertyDialog(),
              ),
            );
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Danh sách nhà trọ',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Bấm "Chuyển sang đây" để đổi nhà trọ đang làm việc — mọi trang khác '
                  '(Phòng, Hóa đơn, Người thuê...) sẽ hiển thị dữ liệu của nhà trọ đó.',
                  style: TextStyle(
                    color: context.colors.textSecondary,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 16),
                for (final property in properties)
                  _PropertyCard(
                    property: property,
                    isSelected: property.id == selectedId,
                  ),
                if (properties.length > 1) ...[
                  const SizedBox(height: 16),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () => showDialog(
                        context: context,
                        builder: (_) =>
                            _CopyConfigDialog(properties: properties),
                      ),
                      icon: const Icon(AppIcons.copyAll),
                      label: const Text('Sao chép cấu hình giữa nhà trọ'),
                    ),
                  ),
                  const SizedBox(height: 32),
                  Text(
                    'Tổng hợp nhiều nhà trọ',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Doanh thu, chi phí, lợi nhuận và tỷ lệ lấp đầy tháng này của TẤT CẢ nhà trọ.',
                    style: TextStyle(
                      color: context.colors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Consumer(
                    builder: (context, ref, _) {
                      final summariesAsync = ref.watch(
                        allPropertySummariesProvider,
                      );
                      return summariesAsync.when(
                        loading: () => const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                        error: (error, _) => Text(userErrorMessage(error)),
                        data: (summaries) =>
                            _MultiPropertySummaryTable(summaries: summaries),
                      );
                    },
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _PropertyCard extends ConsumerWidget {
  const _PropertyCard({required this.property, required this.isSelected});

  final Property property;
  final bool isSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roleAsync = ref.watch(memberRoleForPropertyProvider(property.id));
    final canManageThis =
        roleAsync.valueOrNull == MemberRole.owner ||
        roleAsync.valueOrNull == MemberRole.manager;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: isSelected ? context.colors.primary.withValues(alpha: 0.05) : null,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        property.name,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      if (isSelected)
                        const StatusChip(
                          label: 'Đang làm việc',
                          color: AppSemanticColor.success,
                        ),
                      roleAsync.when(
                        data: (role) => role == null
                            ? const SizedBox.shrink()
                            : StatusChip(
                                label: role.label,
                                color: AppSemanticColor.neutral,
                              ),
                        loading: () => const SizedBox.shrink(),
                        error: (_, __) => const SizedBox.shrink(),
                      ),
                    ],
                  ),
                  if (property.address != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      property.address!,
                      style: TextStyle(color: context.colors.textSecondary),
                    ),
                  ],
                ],
              ),
            ),
            if (canManageThis)
              TextButton.icon(
                icon: const Icon(AppIcons.supportAgent),
                label: const Text('Cổng người thuê'),
                onPressed: () => showDialog(
                  context: context,
                  builder: (_) =>
                      _TenantPortalSettingsDialog(property: property),
                ),
              ),
            if (!isSelected) ...[
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () => selectProperty(ref, property.id),
                child: const Text('Chuyển sang đây'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Dialog cài đặt cổng người thuê (`/tra-cuu`) — chủ trọ/quản lý bật
/// tắt 2 cờ trên `properties` (xem `database/tenant_portal_requests.sql`).
/// CHỈ hiện nút mở dialog này cho owner/manager của ĐÚNG nhà trọ đó
/// (kiểm tra qua `memberRoleForPropertyProvider`, không dùng
/// `canManageProvider` chung vì trang này liệt kê NHIỀU nhà trọ có thể
/// khác vai trò nhau).
class _TenantPortalSettingsDialog extends ConsumerStatefulWidget {
  const _TenantPortalSettingsDialog({required this.property});

  final Property property;

  @override
  ConsumerState<_TenantPortalSettingsDialog> createState() =>
      _TenantPortalSettingsDialogState();
}

class _TenantPortalSettingsDialogState
    extends ConsumerState<_TenantPortalSettingsDialog> {
  late bool _showBilling = widget.property.tenantPortalShowBilling;
  late bool _allowRequests = widget.property.tenantPortalAllowRequests;
  late final _contactPhoneCtrl = TextEditingController(
    text: widget.property.tenantPortalContactPhone,
  );
  bool _submitting = false;

  @override
  void dispose() {
    _contactPhoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    try {
      await ref
          .read(propertyRepositoryProvider)
          .updateTenantPortalSettings(
            propertyId: widget.property.id,
            showBilling: _showBilling,
            allowRequests: _allowRequests,
            contactPhone: _contactPhoneCtrl.text,
          );
      ref.invalidate(myPropertiesProvider);
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã lưu cài đặt cổng người thuê.')),
        );
      }
    } catch (error) {
      if (mounted) {
        final message = error is PostgrestException
            ? userErrorMessage(error)
            : 'Có lỗi xảy ra, vui lòng thử lại.';
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Cài đặt cổng người thuê'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Người thuê tự tra cứu ở trang /tra-cuu bằng mã phòng + số điện thoại, '
              'không cần tài khoản. Chọn những gì họ ĐƯỢC xem/làm ở đó.',
              style: TextStyle(
                color: context.colors.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _showBilling,
              title: const Text('Hiện hóa đơn & tiền điện nước'),
              subtitle: const Text(
                'Hóa đơn, tiền điện/nước, trạng thái đã thanh toán hay chưa, tiền thuê, '
                'tiền cọc. Tắt thì người thuê chỉ thấy thông tin hợp đồng cơ bản '
                '(phòng, thời hạn, danh sách người ở).',
              ),
              onChanged: (v) => setState(() => _showBilling = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _allowRequests,
              title: const Text('Nhận yêu cầu/phản hồi qua cổng'),
              subtitle: const Text(
                'Cho người thuê gửi yêu cầu sửa chữa, khiếu nại... ngay từ trang tra cứu — '
                'xem và xử lý ở trang "Yêu cầu người thuê".',
              ),
              onChanged: (v) => setState(() => _allowRequests = v),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _contactPhoneCtrl,
              decoration: const InputDecoration(
                labelText: 'SĐT liên hệ (hiện cho người thuê)',
                helperText:
                    'Luôn hiện ở cổng tra cứu, không phải số liệu tài chính nên '
                    'không bị tắt cùng "Hiện hóa đơn & tiền điện nước". Để trống '
                    'nếu không muốn hiện.',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.phone,
            ),
          ],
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
              : const Text('Lưu'),
        ),
      ],
    );
  }
}

class _MultiPropertySummaryTable extends StatelessWidget {
  const _MultiPropertySummaryTable({required this.summaries});

  final List<PropertySummary> summaries;

  @override
  Widget build(BuildContext context) {
    if (summaries.isEmpty) return const Text('Chưa có dữ liệu.');

    final totalRevenue = summaries.fold<int>(
      0,
      (s, p) => s + p.revenueThisMonth,
    );
    final totalExpense = summaries.fold<int>(
      0,
      (s, p) => s + p.expenseThisMonth,
    );
    final totalProfit = totalRevenue - totalExpense;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('Nhà trọ')),
                  DataColumn(label: Text('Doanh thu'), numeric: true),
                  DataColumn(label: Text('Chi phí'), numeric: true),
                  DataColumn(label: Text('Lợi nhuận'), numeric: true),
                  DataColumn(label: Text('Lấp đầy'), numeric: true),
                  DataColumn(label: Text('Công nợ'), numeric: true),
                ],
                rows: [
                  for (final s in summaries)
                    DataRow(
                      cells: [
                        DataCell(Text(s.propertyName)),
                        DataCell(Text(formatCurrency(s.revenueThisMonth))),
                        DataCell(Text(formatCurrency(s.expenseThisMonth))),
                        DataCell(
                          Text(
                            formatCurrency(s.profitThisMonth),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: s.profitThisMonth < 0
                                  ? context.colors.danger
                                  : context.colors.success,
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            '${s.occupancyRate.toStringAsFixed(0)}% '
                            '(${s.occupiedRooms}/${s.totalRooms})',
                          ),
                        ),
                        DataCell(
                          Text(
                            formatCurrency(s.outstandingDebt),
                            style: TextStyle(
                              color: s.outstandingDebt > 0
                                  ? context.colors.danger
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 24,
              runSpacing: 8,
              children: [
                Text(
                  'Tổng doanh thu: ${formatCurrency(totalRevenue)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  'Tổng chi phí: ${formatCurrency(totalExpense)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  'Tổng lợi nhuận: ${formatCurrency(totalProfit)}',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: totalProfit < 0
                        ? context.colors.danger
                        : context.colors.success,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CreatePropertyDialog extends ConsumerStatefulWidget {
  const _CreatePropertyDialog();

  @override
  ConsumerState<_CreatePropertyDialog> createState() =>
      _CreatePropertyDialogState();
}

class _CreatePropertyDialogState extends ConsumerState<_CreatePropertyDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _billingDayCtrl = TextEditingController(text: '1');
  final _dueDayCtrl = TextEditingController(text: '10');
  bool _submitting = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _addressCtrl.dispose();
    _billingDayCtrl.dispose();
    _dueDayCtrl.dispose();
    super.dispose();
  }

  int? _parseDay(String value) {
    final n = int.tryParse(value.trim());
    if (n == null || n < 1 || n > 28) return null;
    return n;
  }

  Future<void> _submit() async {
    if (_submitting || !_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);
    try {
      final property = await ref
          .read(propertyRepositoryProvider)
          .createProperty(
            name: _nameCtrl.text.trim(),
            address: _addressCtrl.text.trim().isEmpty
                ? null
                : _addressCtrl.text.trim(),
            defaultBillingDay: _parseDay(_billingDayCtrl.text) ?? 1,
            defaultDueDay: _parseDay(_dueDayCtrl.text) ?? 10,
          );
      ref.invalidate(myPropertiesProvider);
      // Chuyển luôn sang nhà trọ mới tạo — người dùng vừa tạo thường
      // muốn làm việc ngay với nó (thêm phòng, mời nhân viên...).
      selectProperty(ref, property.id);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        final message = userErrorMessage(
          error,
          fallback: 'Chưa tạo được nhà trọ. Kiểm tra kết nối và thử lại.',
        );
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Thêm nhà trọ'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Tên nhà trọ *'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Bắt buộc' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _addressCtrl,
                decoration: const InputDecoration(
                  labelText: 'Địa chỉ (tùy chọn)',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _billingDayCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Ngày chốt hóa đơn',
                        helperText: '1–28',
                      ),
                      keyboardType: TextInputType.number,
                      validator: (v) =>
                          _parseDay(v ?? '') == null ? 'Nhập 1–28' : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _dueDayCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Hạn đóng tiền',
                        helperText: '1–28',
                      ),
                      keyboardType: TextInputType.number,
                      validator: (v) =>
                          _parseDay(v ?? '') == null ? 'Nhập 1–28' : null,
                    ),
                  ),
                ],
              ),
            ],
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
              : const Text('Tạo nhà trọ'),
        ),
      ],
    );
  }
}

class _CopyConfigDialog extends ConsumerStatefulWidget {
  const _CopyConfigDialog({required this.properties});

  final List<Property> properties;

  @override
  ConsumerState<_CopyConfigDialog> createState() => _CopyConfigDialogState();
}

class _CopyConfigDialogState extends ConsumerState<_CopyConfigDialog> {
  late Property _source;
  late Property _target;
  bool _copyServices = true;
  bool _copyTemplate = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _source = widget.properties.first;
    _target = widget.properties.length > 1
        ? widget.properties[1]
        : widget.properties.first;
  }

  Future<void> _submit() async {
    if (_source.id == _target.id) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nhà trọ nguồn và đích phải khác nhau.')),
      );
      return;
    }
    if (!_copyServices && !_copyTemplate) return;

    setState(() => _submitting = true);
    final messages = <String>[];
    try {
      if (_copyServices) {
        final count = await ref
            .read(serviceRepositoryProvider)
            .copyServicesTo(
              sourcePropertyId: _source.id,
              targetPropertyId: _target.id,
            );
        messages.add('Đã sao chép $count dịch vụ mới.');
      }
      if (_copyTemplate) {
        await ref
            .read(contractTemplateRepositoryProvider)
            .copyTemplateTo(
              sourcePropertyId: _source.id,
              targetPropertyId: _target.id,
            );
        ref.invalidate(contractTemplateProvider(_target.id));
        messages.add('Đã sao chép mẫu hợp đồng (ghi đè mẫu cũ nếu có).');
      }
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(messages.join(' '))));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userErrorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sao chép cấu hình giữa nhà trọ'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Sao chép TỪ:'),
            DropdownButton<Property>(
              isExpanded: true,
              value: _source,
              items: widget.properties
                  .map((p) => DropdownMenuItem(value: p, child: Text(p.name)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _source = v);
              },
            ),
            const SizedBox(height: 12),
            const Text('Sang (ĐÍCH):'),
            DropdownButton<Property>(
              isExpanded: true,
              value: _target,
              items: widget.properties
                  .map((p) => DropdownMenuItem(value: p, child: Text(p.name)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _target = v);
              },
            ),
            const SizedBox(height: 16),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _copyServices,
              title: const Text('Dịch vụ (wifi, gửi xe, vệ sinh...)'),
              subtitle: const Text(
                'Chỉ thêm dịch vụ chưa có ở nhà trọ đích, không ghi đè.',
              ),
              onChanged: (v) => setState(() => _copyServices = v ?? false),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _copyTemplate,
              title: const Text('Mẫu hợp đồng'),
              subtitle: const Text(
                'GHI ĐÈ mẫu hợp đồng hiện có ở nhà trọ đích (nếu có).',
              ),
              onChanged: (v) => setState(() => _copyTemplate = v ?? false),
            ),
          ],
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
              : const Text('Sao chép'),
        ),
      ],
    );
  }
}
