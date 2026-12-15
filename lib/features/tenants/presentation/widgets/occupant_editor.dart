import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/user_error.dart';
import '../../../auth/domain/tenant_phone.dart';
import '../../application/contract_providers.dart';
import '../../application/tenant_providers.dart';
import '../../domain/contract.dart';
import '../../domain/contract_expiry.dart';
import '../../domain/tenant.dart';

/// Một người ở thêm trong hợp đồng: chọn hồ sơ có sẵn hoặc nhập người mới.
class OccupantDraft {
  bool useExisting = true;
  String? tenantId;
  final name = TextEditingController();
  final phone = TextEditingController();

  String get displayName => name.text.trim();
  String? get phoneOrNull {
    final value = phone.text.trim();
    return value.isEmpty ? null : value;
  }

  void dispose() {
    name.dispose();
    phone.dispose();
  }
}

String? occupantPhoneError(String? value) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) return null;
  return normalizeTenantPhone(text) == null
      ? 'Nhập SĐT di động Việt Nam hợp lệ'
      : null;
}

/// Lưu một người ở thêm vào hợp đồng đã tồn tại. Trả về tên hiển thị.
Future<String> saveOccupant(
  WidgetRef ref, {
  required String propertyId,
  required String contractId,
  required DateTime movedInAt,
  required OccupantDraft draft,
  required List<Tenant> knownTenants,
}) async {
  var tenantId = draft.tenantId;
  var label = draft.displayName;
  if (draft.useExisting) {
    final existing = knownTenants.where((t) => t.id == tenantId).firstOrNull;
    if (tenantId == null || existing == null) {
      throw const ContractValidationException('Vui lòng chọn người ở thêm.');
    }
    label = existing.fullName;
  } else {
    final created = await ref.read(tenantRepositoryProvider).createTenant(
          propertyId: propertyId,
          fullName: draft.displayName,
          phone: draft.phoneOrNull,
        );
    tenantId = created.id;
  }
  await ref.read(contractRepositoryProvider).addTenantToContract(
        contractId: contractId,
        tenantId: tenantId,
        movedInAt: movedInAt,
      );
  return label;
}

/// Danh sách các hàng nhập "người ở cùng". Trạng thái do widget cha giữ.
class OccupantEditor extends StatelessWidget {
  const OccupantEditor({
    super.key,
    required this.drafts,
    required this.tenants,
    required this.excludedTenantIds,
    required this.enabled,
    required this.onChanged,
  });

  final List<OccupantDraft> drafts;
  final List<Tenant> tenants;
  final Set<String> excludedTenantIds;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    Set<String> selectedElsewhere(OccupantDraft self) => {
          ...excludedTenantIds,
          for (final d in drafts)
            if (!identical(d, self) && d.useExisting && d.tenantId != null)
              d.tenantId!,
        };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < drafts.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                        child: Text('Người ở cùng ${i + 1}',
                            style: Theme.of(context).textTheme.titleSmall)),
                    IconButton(
                        tooltip: 'Bỏ người này',
                        onPressed: enabled
                            ? () {
                                drafts.removeAt(i).dispose();
                                onChanged();
                              }
                            : null,
                        icon: const Icon(AppIcons.close)),
                  ]),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('Có sẵn')),
                      ButtonSegment(value: false, label: Text('Thêm mới')),
                    ],
                    selected: {drafts[i].useExisting},
                    onSelectionChanged: enabled
                        ? (s) {
                            drafts[i].useExisting = s.first;
                            onChanged();
                          }
                        : null,
                  ),
                  const SizedBox(height: 8),
                  if (drafts[i].useExisting)
                    _existing(drafts[i], selectedElsewhere(drafts[i]))
                  else ...[
                    TextFormField(
                      controller: drafts[i].name,
                      enabled: enabled,
                      decoration:
                          const InputDecoration(labelText: 'Họ và tên *'),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Bắt buộc' : null,
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: drafts[i].phone,
                      enabled: enabled,
                      keyboardType: TextInputType.phone,
                      decoration:
                          const InputDecoration(labelText: 'Số điện thoại'),
                      validator: occupantPhoneError,
                    ),
                  ],
                ],
              ),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: enabled
                ? () {
                    drafts.add(OccupantDraft());
                    onChanged();
                  }
                : null,
            icon: const Icon(AppIcons.personAddAlt1),
            label: const Text('Thêm người ở cùng'),
          ),
        ),
      ],
    );
  }

  Widget _existing(OccupantDraft draft, Set<String> taken) {
    final options = tenants.where((t) => !taken.contains(t.id)).toList();
    if (tenants.isEmpty) {
      return const Text('Chưa có hồ sơ nào. Hãy chọn "Thêm mới".');
    }
    return DropdownButtonFormField<String>(
      key:
          ValueKey('occ:${draft.hashCode}:${draft.tenantId}:${options.length}'),
      initialValue:
          options.any((t) => t.id == draft.tenantId) ? draft.tenantId : null,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Chọn người ở *'),
      validator: (v) => v == null ? 'Vui lòng chọn người ở.' : null,
      items: options
          .map((t) => DropdownMenuItem(
              value: t.id,
              child: Text(
                  '${t.fullName}${t.phone == null ? '' : ' · ${t.phone}'}',
                  overflow: TextOverflow.ellipsis)))
          .toList(),
      onChanged: enabled
          ? (v) {
              draft.tenantId = v;
              onChanged();
            }
          : null,
    );
  }
}

/// Thêm người ở vào hợp đồng còn hiệu lực đã có.
class AddOccupantDialog extends ConsumerStatefulWidget {
  const AddOccupantDialog(
      {super.key, required this.contract, required this.propertyId});
  final ContractView contract;
  final String propertyId;
  @override
  ConsumerState<AddOccupantDialog> createState() => _AddOccupantDialogState();
}

class _AddOccupantDialogState extends ConsumerState<AddOccupantDialog> {
  final _formKey = GlobalKey<FormState>();
  final _drafts = <OccupantDraft>[OccupantDraft()];
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final d in _drafts) {
      d.dispose();
    }
    super.dispose();
  }

  Future<void> _save(List<Tenant> tenants) async {
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final today = DateTime.now();
    final movedIn = DateTime(today.year, today.month, today.day);
    final failed = <String>[];
    var saved = 0;
    for (final draft in List.of(_drafts)) {
      try {
        await saveOccupant(ref,
            propertyId: widget.propertyId,
            contractId: widget.contract.id,
            movedInAt: movedIn,
            draft: draft,
            knownTenants: tenants);
        saved++;
        _drafts.remove(draft);
        draft.dispose();
      } catch (error) {
        failed.add(userErrorMessage(error,
            fallback:
                'Chưa thêm được ${draft.useExisting ? 'người đã chọn' : draft.displayName}.'));
      }
    }
    ref.invalidate(contractsProvider);
    ref.invalidate(tenantsProvider);
    if (!mounted) return;
    if (failed.isEmpty) {
      Navigator.pop(context, saved);
      return;
    }
    setState(() {
      _busy = false;
      _error = saved > 0
          ? 'Đã thêm $saved người. Còn lỗi: ${failed.join(' ')}'
          : failed.join(' ');
      if (_drafts.isEmpty) _drafts.add(OccupantDraft());
    });
  }

  @override
  Widget build(BuildContext context) {
    final tenantsAsync = ref.watch(tenantsProvider);
    final inContract = widget.contract.tenants.map((t) => t.tenantId).toSet();
    return AlertDialog(
      title: Text('Thêm người ở · Phòng ${widget.contract.roomCode}'),
      content: SizedBox(
        width: 460,
        child: tenantsAsync.when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => Text(userErrorMessage(e)),
          data: (tenants) => Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Hiện có: ${widget.contract.tenantNamesDisplay}'),
                  const SizedBox(height: 12),
                  OccupantEditor(
                    drafts: _drafts,
                    tenants: tenants,
                    excludedTenantIds: inContract,
                    enabled: !_busy,
                    onChanged: () => setState(() {}),
                  ),
                  if (_error != null)
                    Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: SelectableText(_error!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error))),
                ],
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('Đóng')),
        FilledButton(
            onPressed: _busy || _drafts.isEmpty || !tenantsAsync.hasValue
                ? null
                : () => _save(tenantsAsync.requireValue),
            child: Text(_busy ? 'Đang lưu…' : 'Lưu')),
      ],
    );
  }
}
