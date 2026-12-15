import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../shared/widgets/workspace_app_bar.dart';
import '../../../shared/widgets/workspace_theme_toggle.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:async';
import '../../auth/application/auth_providers.dart';
import '../../auth/domain/tenant_email.dart';
import 'tenant_workspace.dart';
import '../../notifications/presentation/notification_center.dart';

import '../application/tenant_portal_providers.dart';
import '../domain/tenant_portal_data.dart';
import '../domain/tenant_portal_extras.dart';

class TenantPortalPage extends ConsumerStatefulWidget {
  const TenantPortalPage({super.key});
  @override
  ConsumerState<TenantPortalPage> createState() => _TenantPortalPageState();
}

class _TenantPortalPageState extends ConsumerState<TenantPortalPage> {
  List<Map<String, dynamic>> _contracts = [];
  String? _contractId, _error;
  TenantPortalResult? _result;
  TenantPortalExtras _extras = TenantPortalExtras.empty;
  bool _loading = true, _refreshing = false, _linkingEmail = false;
  bool _extrasFailed = false;
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh({String? selected}) async {
    if (_refreshing) return;
    _refreshing = true;
    if (selected != null) {
      setState(() {
        _contractId = selected;
        _result = null;
        _loading = true;
      });
    }
    try {
      final repo = ref.read(tenantPortalRepositoryProvider);
      final contracts = await repo.myContracts();
      final id = contracts.any((c) => c['contract_id'] == _contractId)
          ? _contractId
          : contracts.firstOrNull?['contract_id'] as String?;
      if (!mounted) return;
      setState(() {
        if (id != _contractId) {
          _result = null;
          _extras = TenantPortalExtras.empty;
          _loading = true;
        }
        _contracts = contracts;
        _contractId = id;
      });
      TenantPortalResult? result;
      try {
        result = id == null ? null : await repo.lookupContract(id);
      } catch (_) {
        if (mounted) {
          setState(() {
            _result = null;
            _extras = TenantPortalExtras.empty;
            _loading = false;
            _error =
                'Chưa tải được thông tin phòng. Bạn có thể mở Tin nhắn hoặc thử tải lại.';
          });
        }
        return;
      }
      // Dữ liệu bổ sung (QR, tài sản, gia hạn...) lỗi không được làm hỏng cả trang.
      var extras = TenantPortalExtras.empty;
      var extrasFailed = false;
      if (id != null && result != null) {
        try {
          extras = await repo.extras(id);
        } catch (_) {
          extras = TenantPortalExtras.empty;
          extrasFailed = true;
        }
      }
      if (mounted) {
        setState(() {
          _contracts = contracts;
          _contractId = id;
          _result = result;
          _extras = extras;
          _extrasFailed = extrasFailed;
          _error = null;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _result = null;
          _extras = TenantPortalExtras.empty;
          _contracts = [];
          _contractId = null;
          _loading = false;
          _error =
              'Không tải được phòng được cấp quyền. Thử lại hoặc liên hệ chủ trọ.';
        });
      }
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _linkEmail() async {
    final form = GlobalKey<FormState>();
    final email = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Thêm email đăng nhập'),
        content: Form(
          key: form,
          child: TextFormField(
            autofocus: true,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(
              labelText: 'Email của bạn',
              helperText: 'Bạn sẽ nhận được liên kết xác nhận.',
            ),
            validator: (value) => normalizeTenantEmail(value ?? '') == null
                ? 'Nhập địa chỉ email hợp lệ'
                : null,
            onSaved: (value) =>
                Navigator.of(context).pop(normalizeTenantEmail(value!)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) form.currentState!.save();
            },
            child: const Text('Gửi xác nhận'),
          ),
        ],
      ),
    );
    if (email == null || !mounted || _linkingEmail) return;

    setState(() => _linkingEmail = true);
    var message =
        'Hãy mở email và bấm liên kết xác nhận. Sau đó bạn có thể dùng email để đăng nhập.';
    try {
      await ref.read(authRepositoryProvider).linkTenantEmail(email);
    } catch (_) {
      message =
          'Chưa thể thêm email. Hãy kiểm tra địa chỉ và thử lại hoặc liên hệ chủ trọ.';
    }
    if (!mounted) return;
    setState(() => _linkingEmail = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _signOut() async {
    try {
      await ref.read(authRepositoryProvider).signOut();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Chưa đăng xuất được. Vui lòng thử lại.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected =
        _contracts.where((c) => c['contract_id'] == _contractId).firstOrNull;
    final user = ref.watch(currentUserProvider);
    final canLinkEmail = user?.appMetadata['tenant_account'] == true &&
        (user?.email ?? '').isEmpty;
    final theme = Theme.of(context);
    final readableTheme = theme.copyWith(
      textTheme: theme.textTheme.copyWith(
        bodyLarge:
            theme.textTheme.bodyLarge?.copyWith(fontSize: 16, height: 1.6),
        bodyMedium:
            theme.textTheme.bodyMedium?.copyWith(fontSize: 15, height: 1.6),
        labelLarge: theme.textTheme.labelLarge
            ?.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        labelStyle: theme.textTheme.bodyLarge?.copyWith(fontSize: 16),
      ),
    );
    return Theme(
      data: readableTheme,
      child: Scaffold(
        appBar: WorkspaceAppBar(
          title: const Text('Phòng của tôi'),
          automaticallyImplyLeading: false,
          actions: [
            const WorkspaceThemeToggle(),
            if (_contractId != null)
              NotificationBell(
                  scope: (propertyId: null, contractId: _contractId)),
            if (canLinkEmail)
              IconButton(
                onPressed: _linkingEmail ? null : _linkEmail,
                tooltip: 'Thêm email đăng nhập',
                icon: const Icon(AppIcons.alternateEmail),
              ),
            IconButton(
                onPressed: _refreshing ? null : () => _refresh(),
                tooltip: 'Tải lại',
                icon: const Icon(AppIcons.refresh)),
            IconButton(
                tooltip: 'Đăng xuất',
                onPressed: _signOut,
                icon: const Icon(AppIcons.logout)),
          ],
        ),
        body: TenantWorkspace(
          key: ValueKey('${user?.id}/${_contractId ?? "no-room"}'),
          result: _result,
          extras: _extras,
          extrasFailed: _extrasFailed,
          contractId: _contractId,
          roomCode: selected?['room_code'] as String? ?? '',
          phone: selected?['phone'] as String? ?? '',
          loading: _loading,
          error: _error,
          onRefresh: () => _refresh(),
          onLinkEmail: _linkEmail,
          onSignOut: _signOut,
          selector: _contracts.length <= 1
              ? null
              : DropdownButtonFormField<String>(
                  initialValue: _contractId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                      labelText: 'Nhà và phòng được cấp quyền'),
                  items: _contracts
                      .map((contract) => DropdownMenuItem(
                          value: contract['contract_id'] as String,
                          child: Text(
                            '${contract['property_name']} · Phòng ${contract['room_code']}',
                            overflow: TextOverflow.ellipsis,
                          )))
                      .toList(),
                  onChanged: _refreshing
                      ? null
                      : (value) {
                          if (value != null) _refresh(selected: value);
                        },
                ),
        ),
      ),
    );
  }
}
