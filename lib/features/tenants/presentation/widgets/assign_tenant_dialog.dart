import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/utils/user_error.dart';
import '../../../properties/application/property_providers.dart';
import '../../application/tenant_providers.dart';
import '../../domain/tenant.dart';

/// Explicitly assign legacy profiles; never silently mix houses' registries.
class AssignTenantDialog extends ConsumerStatefulWidget {
  const AssignTenantDialog({super.key});
  @override
  ConsumerState<AssignTenantDialog> createState() => _AssignTenantDialogState();
}

class _AssignTenantDialogState extends ConsumerState<AssignTenantDialog> {
  late final String? _propertyId;
  late final String? _propertyName;
  late Future<List<Tenant>> _rows;
  String? _selected, _error;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    final property = ref.read(currentPropertyProvider);
    _propertyId = property?.id;
    _propertyName = property?.name;
    _rows = _load();
  }

  Future<List<Tenant>> _load() async {
    final id = _propertyId;
    if (id == null) return [];
    return ref
        .read(tenantRepositoryProvider)
        .fetchTenants(id, unassigned: true);
  }

  void _reload() {
    setState(() {
      _selected = null;
      _error = null;
      _rows = _load();
    });
  }

  Future<void> _assign() async {
    final propertyId = _propertyId;
    if (_busy ||
        _selected == null ||
        propertyId == null ||
        ref.read(currentPropertyProvider)?.id != propertyId) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(tenantRepositoryProvider)
          .assignTenant(propertyId, _selected!);
      if (!mounted) return;
      ref.invalidate(tenantsProvider);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = userErrorMessage(error,
              fallback:
                  'Chưa gán được hồ sơ. Hãy kiểm tra kết nối và thử lại.');
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final propertyMatches = _propertyId != null &&
        ref.watch(currentPropertyProvider)?.id == _propertyId;
    return PopScope(
        canPop: !_busy,
        child: AlertDialog(
          title: const Text('Gán hồ sơ chưa có nhà'),
          content: SizedBox(
              width: 440,
              child: !propertyMatches
                  ? const Text(
                      'Hãy chọn nhà trọ rồi mở lại chức năng gán hồ sơ.')
                  : FutureBuilder<List<Tenant>>(
                      future: _rows,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState != ConnectionState.done) {
                          return const LinearProgressIndicator();
                        }
                        if (snapshot.hasError) {
                          return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(userErrorMessage(snapshot.error,
                                    fallback: 'Chưa tải được hồ sơ chưa gán.')),
                                TextButton(
                                    onPressed: _reload,
                                    child: const Text('Tải lại')),
                              ]);
                        }
                        if (!snapshot.hasData) {
                          return const LinearProgressIndicator();
                        }
                        final tenants = snapshot.data!;
                        if (tenants.isEmpty) {
                          return const Text(
                              'Bạn không có hồ sơ chưa thuộc nhà trọ nào.');
                        }
                        return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('Gán hồ sơ vào $_propertyName.'),
                              const SizedBox(height: 12),
                              DropdownButtonFormField<String>(
                                  key: ObjectKey(tenants),
                                  isExpanded: true,
                                  items: tenants
                                      .map((t) => DropdownMenuItem(
                                          value: t.id,
                                          child: Text(
                                              '${t.fullName} · ${t.phone ?? "Chưa có SĐT"}',
                                              overflow: TextOverflow.ellipsis)))
                                      .toList(),
                                  onChanged: _busy
                                      ? null
                                      : (v) => setState(() => _selected = v),
                                  decoration: const InputDecoration(
                                      labelText: 'Hồ sơ người thuê')),
                              if (_error != null) ...[
                                Text(_error!),
                                TextButton(
                                    onPressed: _busy ? null : _reload,
                                    child: const Text('Tải lại danh sách')),
                              ],
                            ]);
                      })),
          actions: [
            TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context),
                child: const Text('Đóng')),
            FilledButton(
                onPressed: _busy || _selected == null || !propertyMatches
                    ? null
                    : _assign,
                child: Text(_busy ? 'Đang gán…' : 'Gán vào nhà này'))
          ],
        ));
  }
}
