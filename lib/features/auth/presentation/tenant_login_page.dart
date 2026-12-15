import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../shared/widgets/auth_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../application/auth_providers.dart';
import '../domain/tenant_email.dart';
import '../domain/tenant_phone.dart';

class TenantLoginPage extends ConsumerStatefulWidget {
  const TenantLoginPage({super.key});
  @override
  ConsumerState<TenantLoginPage> createState() => _TenantLoginPageState();
}

class _TenantLoginPageState extends ConsumerState<TenantLoginPage> {
  final _form = GlobalKey<FormState>();
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false, _hidden = true;
  String? _error;
  @override
  void dispose() {
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = ref.read(authRepositoryProvider);
      final email = normalizeTenantEmail(_identifier.text);
      if (email != null) {
        await auth.signInWithPassword(email: email, password: _password.text);
      } else {
        await auth.signInWithPhone(
            phone: normalizeTenantPhone(_identifier.text)!,
            password: _password.text);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Không thể đăng nhập. Kiểm tra số điện thoại, email và mật khẩu hoặc liên hệ chủ trọ.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AuthFrame(
      tenant: true,
      buildingScene: true,
      child: AutofillGroup(
          child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(AppIcons.home, size: 52),
                  const SizedBox(height: 16),
                  const Text(
                      'Đăng nhập bằng số điện thoại hoặc email đã xác nhận, cùng mật khẩu của tài khoản người thuê.'),
                  const SizedBox(height: 24),
                  TextFormField(
                      controller: _identifier,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.username],
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                          labelText: 'Số điện thoại hoặc email',
                          hintText: '09xxxxxxxx hoặc email của bạn',
                          border: OutlineInputBorder()),
                      validator: (value) {
                        final identifier = value?.trim() ?? '';
                        if (identifier.isEmpty) {
                          return 'Nhập số điện thoại hoặc email';
                        }
                        if (identifier.contains('@')) {
                          return normalizeTenantEmail(identifier) == null
                              ? 'Nhập địa chỉ email hợp lệ'
                              : null;
                        }
                        return normalizeTenantPhone(identifier) == null
                            ? 'Nhập SĐT di động Việt Nam hợp lệ'
                            : null;
                      }),
                  const SizedBox(height: 16),
                  TextFormField(
                      controller: _password,
                      obscureText: _hidden,
                      autofillHints: const [AutofillHints.password],
                      onFieldSubmitted: (_) => _login(),
                      decoration: InputDecoration(
                          labelText: 'Mật khẩu',
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                              onPressed: () =>
                                  setState(() => _hidden = !_hidden),
                              tooltip:
                                  _hidden ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
                              icon: Icon(_hidden
                                  ? AppIcons.visibility
                                  : AppIcons.visibilityOff))),
                      validator: (v) =>
                          v == null || v.isEmpty ? 'Nhập mật khẩu' : null),
                  if (_error != null)
                    Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(_error!,
                            style: const TextStyle(color: Color(0xFFB4233B)))),
                  const SizedBox(height: 20),
                  FilledButton(
                      onPressed: _busy ? null : _login,
                      child: Text(_busy ? 'Đang đăng nhập…' : 'Đăng nhập')),
                  TextButton(
                      onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => AlertDialog(
                                  title: const Text('Quên mật khẩu?'),
                                  content: const Text(
                                      'Liên hệ chủ trọ để được đặt lại mật khẩu. Không cần mã OTP.'),
                                  actions: [
                                    TextButton(
                                        onPressed: () => Navigator.pop(context),
                                        child: const Text('Đóng'))
                                  ])),
                      child: const Text('Quên mật khẩu?')),
                  TextButton(
                      onPressed: _busy ? null : () => context.go('/login'),
                      child: const Text('Đăng nhập dành cho chủ trọ')),
                ],
              ))));
}
