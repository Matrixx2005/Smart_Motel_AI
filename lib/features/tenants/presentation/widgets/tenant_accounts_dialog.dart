import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../../core/utils/user_error.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../auth/domain/tenant_phone.dart';
import '../../application/tenant_account_providers.dart';
import '../../domain/contract.dart';

class TenantAccountsDialog extends ConsumerStatefulWidget {
  const TenantAccountsDialog({super.key, required this.contract});
  final ContractView contract;
  @override
  ConsumerState<TenantAccountsDialog> createState() =>
      _TenantAccountsDialogState();
}

class _TenantAccountsDialogState extends ConsumerState<TenantAccountsDialog> {
  final _password = TextEditingController();
  String? _tenantId, _message;
  bool _busy = false, _loading = true, _hidden = true, _failed = false;
  List<Map<String, dynamic>> _accounts = [];
  @override
  void initState() {
    super.initState();
    _tenantId = (widget.contract.tenants.where((t) => !t.deleted).firstOrNull ??
            widget.contract.tenants.firstOrNull)
        ?.tenantId;
    _load();
  }

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
      _message = null;
    });
    try {
      final result = await ref
          .read(tenantAccountRepositoryProvider)
          .listAccounts(widget.contract.id);
      if (mounted) {
        setState(() {
          _accounts = result;
          _loading = false;
          _failed = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
          _message = userErrorMessage(error,
              fallback:
                  'Chưa thể tải tài khoản người thuê. Vui lòng thử lại hoặc liên hệ hỗ trợ.');
        });
      }
    }
  }

  Future<void> _act(String action) async {
    final tenantId = _tenantId;
    if (_busy || tenantId == null) return;
    if (action != 'revoke' &&
        (_password.text.length < 8 || _password.text.length > 72)) {
      setState(() => _message = 'Mật khẩu cần từ 8 đến 72 ký tự.');
      return;
    }
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
                title: Text(action == 'revoke'
                    ? 'Thu hồi quyền phòng này?'
                    : action == 'reset'
                        ? 'Đặt lại mật khẩu?'
                        : 'Cấp quyền vào phòng này?'),
                content: Text(action == 'revoke'
                    ? 'Người thuê sẽ không truy cập được hợp đồng này, kể cả khi đang đăng nhập.'
                    : action == 'reset'
                        ? 'Mật khẩu mới áp dụng cho tài khoản SĐT này. Hãy giao mật khẩu trực tiếp cho người thuê.'
                        : 'Hệ thống lấy SĐT từ hồ sơ người thuê đã chọn và gán đúng hợp đồng này. Nếu SĐT đã có tài khoản, giữ mật khẩu hiện tại.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Hủy')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Xác nhận'))
                ]));
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final feedback = await ref
          .read(tenantAccountRepositoryProvider)
          .changeAccount(
              contractId: widget.contract.id,
              tenantId: tenantId,
              action: action,
              password: _password.text);
      if (!mounted) return;
      await _load();
      if (!mounted || _failed) return;
      if (_hasGrant(tenantId) != (action != 'revoke')) {
        setState(() => _message =
            'Chưa xác minh được kết quả. Hãy đóng hộp thoại rồi mở lại để kiểm tra trạng thái.');
        return;
      }
      _password.clear();
      setState(() => _message = feedback);
    } catch (e) {
      if (mounted) {
        setState(() => _message = userErrorMessage(e,
            fallback:
                'Chưa thể xử lý tài khoản. Vui lòng thử lại hoặc liên hệ hỗ trợ.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _tenantDeleted =>
      widget.contract.tenants.any((t) => t.tenantId == _tenantId && t.deleted);

  bool get _tenantMovedOut => widget.contract.tenants
      .any((t) => t.tenantId == _tenantId && t.movedOut && !t.deleted);

  bool get _phoneValid {
    final phone = widget.contract.tenants
        .where((t) => t.tenantId == _tenantId)
        .firstOrNull
        ?.phone;
    return phone != null && normalizeTenantPhone(phone) != null;
  }

  bool _hasGrant(String? tenantId) => _accounts.any((account) =>
      account['tenant_id'] == tenantId && account['revoked'] == false);

  @override
  Widget build(BuildContext context) {
    final granted = _hasGrant(_tenantId);
    return AlertDialog(
      title: Text('Tài khoản người thuê · Phòng ${widget.contract.roomCode}'),
      content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                if (_loading) const LinearProgressIndicator(),
                DropdownButtonFormField<String>(
                    initialValue: _tenantId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'Người thuê trong hợp đồng'),
                    items: widget.contract.tenants
                        .map((t) => DropdownMenuItem(
                            value: t.tenantId,
                            child: Text(
                                '${t.fullName} · ${t.phone ?? "Chưa có SĐT"}${t.deleted ? " (đã xóa)" : t.movedOut ? " (đã chuyển ra)" : ""}',
                                overflow: TextOverflow.ellipsis)))
                        .toList(),
                    onChanged: _busy
                        ? null
                        : (v) => setState(() {
                              _tenantId = v;
                              _password.clear();
                              _message = null;
                            })),
                const SizedBox(height: 12),
                Text(_failed
                    ? 'Chưa tải được trạng thái tài khoản. Các thao tác đang tạm khóa.'
                    : _loading
                        ? 'Đang tải trạng thái tài khoản…'
                        : granted
                            ? 'Đã cấp quyền vào hợp đồng này.'
                            : 'Chưa có quyền hoặc đã thu hồi.'),
                if (_tenantDeleted)
                  Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                          'Hồ sơ người thuê này đã bị xóa nên không thể cấp tài khoản. Hãy khôi phục hồ sơ hoặc thêm người thuê mới vào hợp đồng.',
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)))
                else if (_tenantMovedOut)
                  Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                          'Người này đã chuyển ra khỏi hợp đồng nên không thể cấp tài khoản.',
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)))
                else if (!_phoneValid)
                  Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                          'Người thuê này chưa có SĐT di động Việt Nam hợp lệ. Hãy cập nhật SĐT trong hồ sơ người thuê trước khi cấp tài khoản.',
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error))),
                const SizedBox(height: 12),
                if (!_failed && !_loading) ...[
                  TextField(
                      controller: _password,
                      enabled: !_busy,
                      obscureText: _hidden,
                      enableSuggestions: false,
                      autocorrect: false,
                      decoration: InputDecoration(
                          labelText: 'Mật khẩu chủ trọ đặt',
                          helperText:
                              '8–72 ký tự. Không bắt buộc người thuê đổi mật khẩu.',
                          suffixIcon: IconButton(
                              onPressed: () =>
                                  setState(() => _hidden = !_hidden),
                              icon: Icon(_hidden
                                  ? AppIcons.visibility
                                  : AppIcons.visibilityOff)))),
                  const SizedBox(height: 12),
                  const Text(
                      'SĐT đã có tài khoản: cấp thêm quyền sẽ giữ mật khẩu hiện tại. Đặt lại mật khẩu chỉ được phép khi bạn quản lý mọi hợp đồng còn quyền của tài khoản.'),
                ],
                if (_message != null)
                  Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: SelectableText(_message!)),
                if (_failed)
                  TextButton(
                      onPressed: _busy ? null : _load,
                      child: const Text('Thử tải lại')),
              ]))),
      actions: [
        TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('Đóng')),
        TextButton(
            onPressed: _busy || _loading || _failed || !granted
                ? null
                : () => _act('revoke'),
            child: const Text('Thu hồi quyền')),
        OutlinedButton(
            onPressed: _busy || _loading || _failed || !granted
                ? null
                : () => _act('reset'),
            child: const Text('Đặt lại mật khẩu')),
        FilledButton(
            onPressed: _busy ||
                    _loading ||
                    _failed ||
                    _tenantId == null ||
                    !_phoneValid ||
                    _tenantDeleted ||
                    _tenantMovedOut
                ? null
                : () => _act('grant'),
            child: Text(_busy ? 'Đang xử lý…' : 'Cấp quyền')),
      ],
    );
  }
}
