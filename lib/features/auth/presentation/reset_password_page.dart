import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/auth_error_translator.dart';
import '../application/auth_providers.dart';

class ResetPasswordPage extends ConsumerStatefulWidget {
  const ResetPasswordPage({super.key});
  @override
  ConsumerState<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends ConsumerState<ResetPasswordPage> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _updated = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || (!_updated && !_form.currentState!.validate())) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = ref.read(authRepositoryProvider);
      if (!_updated) {
        await auth.updatePassword(_password.text);
        _updated = true;
        _password.clear();
        _confirm.clear();
      }
      await auth.signOut();
      if (mounted) context.go('/login');
    } catch (error) {
      if (mounted) {
        setState(() => _error = _updated
            ? 'Đã đổi mật khẩu. Chưa đăng xuất được; bấm tiếp tục để thử lại.'
            : translateAuthError(error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = ref.watch(authRepositoryProvider).isSignedIn;
    return Scaffold(
      appBar: AppBar(title: const Text('Đặt lại mật khẩu')),
      body: Center(
          child: SingleChildScrollView(
              child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _form,
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!signedIn) ...[
                      const Text(
                          'Liên kết đã hết hạn hoặc chưa có phiên khôi phục. Về đăng nhập và gửi lại email quên mật khẩu.'),
                      const SizedBox(height: 16),
                      TextButton(
                          onPressed: () => context.go('/login'),
                          child: const Text('Về đăng nhập')),
                    ] else ...[
                      Text(_updated
                          ? 'Mật khẩu đã được cập nhật.'
                          : 'Nhập mật khẩu mới, sau đó đăng nhập lại.'),
                      const SizedBox(height: 16),
                      if (!_updated) ...[
                        TextFormField(
                            controller: _password,
                            enabled: !_busy,
                            obscureText: true,
                            autofillHints: const [AutofillHints.newPassword],
                            decoration: const InputDecoration(
                                labelText: 'Mật khẩu mới (ít nhất 8 ký tự)'),
                            validator: (v) => (v?.length ?? 0) < 8
                                ? 'Mật khẩu phải có ít nhất 8 ký tự'
                                : null),
                        const SizedBox(height: 16),
                        TextFormField(
                            controller: _confirm,
                            enabled: !_busy,
                            obscureText: true,
                            decoration: const InputDecoration(
                                labelText: 'Nhập lại mật khẩu mới'),
                            validator: (v) => v != _password.text
                                ? 'Hai mật khẩu chưa khớp'
                                : null,
                            onFieldSubmitted: (_) => _submit()),
                      ],
                      if (_error != null)
                        Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: Text(_error!,
                                style: TextStyle(
                                    color:
                                        Theme.of(context).colorScheme.error))),
                      const SizedBox(height: 24),
                      FilledButton(
                          onPressed: _busy ? null : _submit,
                          child: Text(_busy
                              ? 'Đang xử lý…'
                              : _updated
                                  ? 'Tiếp tục đăng xuất'
                                  : 'Lưu mật khẩu mới')),
                    ],
                  ]),
            )),
      ))),
    );
  }
}
