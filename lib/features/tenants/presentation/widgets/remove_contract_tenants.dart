import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../application/contract_providers.dart';
import '../../application/tenant_providers.dart';
import '../../domain/contract.dart';

/// Người của hợp đồng còn trong danh sách người thuê (chưa bị xóa).
List<ContractTenantInfo> removableTenants(ContractView contract) =>
    contract.tenants.where((t) => !t.deleted).toList();

/// Danh sách chọn người cần xóa khỏi danh sách người thuê. Dùng trong hộp
/// thoại kết thúc hợp đồng và hộp thoại xóa người thuê của hợp đồng đã kết thúc.
class TenantRemovalPicker extends StatelessWidget {
  const TenantRemovalPicker({
    super.key,
    required this.tenants,
    required this.selected,
    required this.onChanged,
  });

  final List<ContractTenantInfo> tenants;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    if (tenants.isEmpty) return const SizedBox.shrink();
    final all = selected.length == tenants.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        CheckboxListTile(
          key: const ValueKey('remove-tenants-all'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          tristate: true,
          value: all ? true : (selected.isEmpty ? false : null),
          onChanged: (_) => onChanged(
              all ? <String>{} : {for (final t in tenants) t.tenantId}),
          title: const Text('Xóa người thuê khỏi danh sách',
              style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text(
              'Lịch sử hợp đồng, hóa đơn và thanh toán vẫn được giữ.'),
        ),
        for (final t in tenants)
          CheckboxListTile(
            key: ValueKey('remove-tenant-${t.tenantId}'),
            dense: true,
            contentPadding: const EdgeInsets.only(left: 32),
            controlAffinity: ListTileControlAffinity.leading,
            value: selected.contains(t.tenantId),
            onChanged: (v) => onChanged(v == true
                ? {...selected, t.tenantId}
                : ({...selected}..remove(t.tenantId))),
            title: Text(t.fullName),
            subtitle: Text([
              if (t.isRepresentative) 'Đại diện',
              if ((t.phone ?? '').isNotEmpty) t.phone!,
            ].join(' · ')),
          ),
      ],
    );
  }
}

/// Xóa mềm từng người đã chọn. Người đang ở hợp đồng khác còn hiệu lực sẽ
/// được bỏ qua (giữ lại). Trả về (số đã xóa, số giữ lại).
Future<({int removed, int kept})> removeTenants(
    WidgetRef ref, Iterable<String> tenantIds) async {
  var removed = 0, kept = 0;
  final repo = ref.read(tenantRepositoryProvider);
  for (final id in tenantIds) {
    try {
      await repo.softDeleteTenant(id);
      removed++;
    } catch (_) {
      kept++;
    }
  }
  if (removed > 0) {
    ref.invalidate(tenantsProvider);
    ref.invalidate(contractsProvider);
  }
  return (removed: removed, kept: kept);
}

String removalSummary(({int removed, int kept}) result) => [
      if (result.removed > 0) 'đã xóa ${result.removed} người thuê',
      if (result.kept > 0)
        'giữ lại ${result.kept} người vì đang ở hợp đồng khác hoặc chưa xóa được',
    ].join(', ');

/// Hộp thoại xóa người thuê của một hợp đồng đã kết thúc.
Future<void> showRemoveContractTenantsDialog(
    BuildContext context, WidgetRef ref, ContractView contract) async {
  final tenants = removableTenants(contract);
  var selected = {for (final t in tenants) t.tenantId};
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        icon: const Icon(AppIcons.personRemove),
        title: Text('Xóa người thuê phòng ${contract.roomCode}?'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: TenantRemovalPicker(
              tenants: tenants,
              selected: selected,
              onChanged: (v) => setState(() => selected = v),
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Hủy')),
          FilledButton(
            onPressed:
                selected.isEmpty ? null : () => Navigator.pop(context, true),
            style:
                FilledButton.styleFrom(backgroundColor: context.colors.danger),
            child: Text('Xóa ${selected.length} người'),
          ),
        ],
      ),
    ),
  );
  if (confirmed != true) return;
  final result = await removeTenants(ref, selected);
  if (context.mounted) {
    final text = removalSummary(result);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(text.isEmpty
            ? 'Không có thay đổi.'
            : '${text[0].toUpperCase()}${text.substring(1)}.')));
  }
}
